"""Refresh Wayle's GitHub Actions caches under ci-status-wayle.sh's lock."""

import json
import os
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from urllib.parse import quote

LIMIT = int(os.getenv("CI_STATUS_MAX_RUNS") or 20)
PARALLEL = int(os.getenv("CI_STATUS_PARALLEL") or 10)
# Even repositories with no workflows cost an API request on a cache miss.
TTL = int(os.getenv("CI_STATUS_RUN_CACHE_TTL") or 300)


def read_json(path, default):
    try:
        return json.loads(path.read_bytes())
    except (OSError, ValueError):
        return default


def encode(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":")) + "\n"


def publish(path, text):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete_on_close=False) as tmp:
        tmp.write(text.encode())
        tmp.close()
        os.replace(tmp.name, path)


class GitHub:
    def __init__(self):
        self.token = subprocess.check_output(
            ["gh", "auth", "token", "--hostname", "github.com"]
        )
        # Leave room for repo discovery and notifications in Wayle's 30s timeout.
        self.deadline = time.monotonic() + 20

    def batch(self, requests):
        """Multiplex requests over curl's shared connection; results can arrive out of order."""
        if not requests or time.monotonic() >= self.deadline:
            return
        keys = list(requests)
        report = "%{urlnum} %{exitcode} %{response_code} %header{etag}\\n"
        # curl reads the credential from stdin, never from argv or a config file.
        cmd = ["curl", "--disable", "--parallel", "--parallel-max", str(PARALLEL)]
        cmd += ["--variable", "token@-"]
        for i, (endpoint, etag) in enumerate(requests.values()):
            if i:
                cmd.append("--next")
            if etag:
                cmd += ["--header", f"If-None-Match: {etag}"]
            cmd += ["--silent", "--compressed"]
            cmd += ["--connect-timeout", "4", "--max-time", "8"]
            cmd += ["--expand-header", "Authorization: Bearer {{token:trim}}"]
            cmd += ["--write-out", report, "--output", str(i)]
            cmd += ["--url", f"https://api.github.com/repos/{endpoint}"]

        # Keep raw responses in the private runtime directory, off the tablet's eMMC.
        with tempfile.TemporaryDirectory(dir=os.getenv("XDG_RUNTIME_DIR")) as tmp:
            try:
                result = subprocess.run(
                    cmd,
                    check=False,
                    cwd=tmp,
                    input=self.token,
                    stdout=subprocess.PIPE,
                    timeout=max(1, self.deadline - time.monotonic()),
                )
                completed = result.stdout
            except subprocess.TimeoutExpired as exc:
                completed = exc.stdout or b""
            # Only complete lines count: a timeout can cut the last transfer short.
            for line in completed.decode().split("\n")[:-1]:
                index, error, status, tag = line.split(" ", 3)
                if error == "0":
                    data = read_json(Path(tmp, index), {}) if status == "200" else {}
                    yield keys[int(index)], status, tag, data

    def lists(self, repos, endpoint, limit=None):
        """Yield complete lists only. An unchanged runs page needs no workflow lookups."""
        size = min(limit or 100, 100)
        field = "workflow_runs" if endpoint == "runs" else "workflows"
        query = f"{endpoint}?per_page={size}"
        if endpoint == "runs":
            query += "&exclude_pull_requests=true"
        pending = {
            repo: (f"{quote(repo)}/actions/{query}", tag) for repo, tag in repos.items()
        }
        items = {repo: [] for repo in repos}
        page = 1
        while pending:
            more = {}
            for repo, status, tag, data in self.batch(pending):
                if status == "304" and page == 1 and repos[repo]:
                    yield repo, repos[repo], None
                    continue
                if not isinstance(data, dict) or not isinstance(data.get(field), list):
                    continue
                total = data.get("total_count")
                if not isinstance(total, int):
                    continue
                items[repo].extend(data[field])
                count = len(items[repo])
                if (
                    len(data[field]) == size
                    and count < total
                    and (not limit or count < limit)
                ):
                    url = f"{quote(repo)}/actions/{query}&page={page + 1}"
                    more[repo] = (url, None)
                else:
                    # A single ETag cannot validate multiple pages.
                    yield repo, tag if page == 1 else "", items[repo][:limit]
            pending = more
            page += 1

    def runs(self, stale):
        changed = {}
        for repo, tag, runs in self.lists(stale, "runs", LIMIT):
            if not runs:  # 304 (None) or an authoritative empty list ([])
                yield repo, tag, runs
            else:
                changed[repo] = tag, runs

        # Match gh run list's workflowName: the run's own name can be a dynamic
        # job title (notably Dependabot), breaking muting and workflow grouping.
        names = {}
        missing = {}
        for repo, _, workflows in self.lists(dict.fromkeys(changed), "workflows"):
            try:
                ids = {run["workflow_id"] for run in changed[repo][1]}
                names[repo] = {w["id"]: w["name"] for w in workflows}
            except (KeyError, TypeError):
                continue  # A malformed result must not invalidate other repositories.
            for wid in ids - names[repo].keys():
                missing[repo, wid] = (f"{quote(repo)}/actions/workflows/{wid}", None)

        # Deleted workflows can still be fetched by ID. Ruleset workflows can be private.
        for (repo, wid), status, _, workflow in self.batch(missing):
            if status == "404":
                names[repo][wid] = ""
            elif isinstance(workflow, dict) and "name" in workflow:
                names[repo][wid] = workflow["name"]

        for repo, (tag, runs) in changed.items():
            try:
                result = [
                    {
                        "conclusion": r["conclusion"] or "",
                        "createdAt": r["created_at"],
                        "databaseId": r["id"],
                        "displayTitle": r["display_title"] or "",
                        "headBranch": r["head_branch"] or "",
                        "headSha": r["head_sha"] or "",
                        "status": r["status"],
                        "url": r["html_url"],
                        "workflowName": names[repo][r["workflow_id"]],
                    }
                    for r in runs
                ]
            except (KeyError, TypeError):
                # Incomplete run or failed workflow lookup: keep the last good cache.
                continue
            yield repo, tag, result


def load_runs(state, repos, action):
    # Keep the existing per-repo arrays. Bind each validator to its local file
    # so deleting/replacing a cache can never make a 304 hide missing data.
    index_path = state / "run-checks.json"
    checks = read_json(index_path, {})
    if not isinstance(checks, dict):
        checks = {}
    files = {repo: state / f"cache_{repo.replace('/', '_')}.json" for repo in repos}
    cached, stale = {}, {}
    now = int(time.time())
    for repo, path in files.items():
        runs = read_json(path, None)
        if not isinstance(runs, list) or not all(
            isinstance(r, dict) and "databaseId" in r and "createdAt" in r for r in runs
        ):
            stale[repo] = None
            continue
        cached[repo] = runs
        mtime = path.stat().st_mtime_ns
        check = checks.get(repo, {})
        if (
            not isinstance(check, dict)
            or check.get("mtime") != mtime
            or not isinstance(check.get("checked"), int)
        ):
            check = {}
        if action == "refresh" or check.get("limit", LIMIT) != LIMIT:
            stale[repo] = None
        elif now - check.get("checked", mtime // 1_000_000_000) >= TTL:
            stale[repo] = check.get("etag")

    if stale and action != "cached":
        updated = False
        for repo, tag, runs in GitHub().runs(stale):
            if runs is not None and runs != cached.get(repo):
                publish(files[repo], encode(runs))
                cached[repo] = runs
            checks[repo] = {
                "checked": int(time.time()),
                "mtime": files[repo].stat().st_mtime_ns,
                "limit": LIMIT,
                "etag": tag,
            }
            updated = True
        # A batch of unchanged repos costs one small write, not a rewrite per repo.
        if updated:
            publish(index_path, encode(checks))

    snapshot = encode(
        [dict(run, repository=repo) for repo in repos for run in cached.get(repo, [])]
    )
    combined = state / "all-runs.json"
    if action != "cached" and (
        not combined.exists() or combined.read_bytes() != snapshot.encode()
    ):
        publish(combined, snapshot)
    return snapshot


if __name__ == "__main__":
    sys.stdout.write(load_runs(Path(sys.argv[1]), json.load(sys.stdin), sys.argv[2]))
