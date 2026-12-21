#!/usr/bin/env python3
"""Update stable GitHub release pins found in literal fetchFromGitHub blocks.

Proposed updates are audited with the shared config audit library before writing
the PR report, step summary and optional PR comment.
"""

import argparse
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

import config_audit_lib as audit_lib

ROOT = Path(__file__).resolve().parents[2]
TAG = re.compile(r"^v?\d+\.\d+(?:\.\d+){0,2}$")
SOURCE_AUDIT_MARKER = "<!-- nix-github-source-update-audit -->"
FETCH = re.compile(r"\bfetchFromGitHub\s*\{")
FIELDS = {
    k: re.compile(r"(?m)^[ \t]*" + k + r'[ \t]*=[ \t]*"([^"]+)"[ \t]*;')
    for k in ("owner", "repo", "rev", "tag", "hash", "sha256")
}
VERSION = re.compile(r'(?m)^([ \t]*version[ \t]*=[ \t]*")([^"]+)(";)')
SUBMODULE = re.compile(r"(?m)^[ \t]*fetchSubmodules[ \t]*=[ \t]*true[ \t]*;")
SOURCE_ROOT = re.compile(
    r'sourceRoot[ \t]*=[ \t]*"\$\x7bfinalAttrs\.src\.name\}([^"]*)";'
)


def mask(text):
    out = list(text)
    i = 0
    mode = "code"
    depth = 0
    while i < len(text):
        if mode == "code":
            if text.startswith("/*", i):
                out[i : i + 2] = "  "
                depth = 1
                mode = "comment"
                i += 2
            elif text[i] == "#":
                out[i] = " "
                mode = "line"
                i += 1
            elif text.startswith("''", i):
                out[i : i + 2] = "  "
                mode = "indent"
                i += 2
            elif text[i] == '"':
                out[i] = " "
                mode = "double"
                i += 1
            else:
                i += 1
        elif mode == "line":
            if text[i] == "\n":
                mode = "code"
            else:
                out[i] = " "
            i += 1
        elif mode == "comment":
            if text.startswith("/*", i):
                out[i : i + 2] = "  "
                depth += 1
                i += 2
            elif text.startswith("*/", i):
                out[i : i + 2] = "  "
                depth -= 1
                i += 2
                if depth == 0:
                    mode = "code"
            else:
                if text[i] != "\n":
                    out[i] = " "
                i += 1
        elif mode == "double":
            if text[i] == "\\":
                out[i] = " "
                if i + 1 < len(text):
                    if text[i + 1] != "\n":
                        out[i + 1] = " "
                    i += 2
                else:
                    i += 1
            elif text[i] == '"':
                out[i] = " "
                mode = "code"
                i += 1
            else:
                if text[i] != "\n":
                    out[i] = " "
                i += 1
        else:
            if text.startswith("'''", i):
                out[i : i + 3] = "   "
                i += 3
            elif text.startswith("''", i):
                out[i : i + 2] = "  "
                mode = "code"
                i += 2
            else:
                if text[i] != "\n":
                    out[i] = " "
                i += 1
    return "".join(out)


def brace_pairs(text):
    stack = []
    result = []
    for i, ch in enumerate(text):
        if ch == "{":
            stack.append(i)
        elif ch == "}" and stack:
            result.append((stack.pop(), i))
    return result


class GitHub:
    def __init__(self):
        self.token = os.environ.get("GITHUB_TOKEN", "")

    def get(self, url):
        headers = {
            "User-Agent": "nix-github-source-updater",
            "Accept": "application/vnd.github+json",
        }
        if self.token:
            headers["Authorization"] = "Bearer " + self.token
        with urllib.request.urlopen(
            urllib.request.Request(url, headers=headers), timeout=60
        ) as r:
            return r.read()

    def release(self, owner, repo):
        try:
            return json.loads(
                self.get(f"https://api.github.com/repos/{owner}/{repo}/releases/latest")
            )
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return None
            raise

    def latest_commit(self, owner, repo):
        repository = json.loads(
            self.get(f"https://api.github.com/repos/{owner}/{repo}")
        )
        branch = repository.get("default_branch")
        if not branch:
            return None
        try:
            commit = json.loads(
                self.get(
                    f"https://api.github.com/repos/{owner}/{repo}/commits/{urllib.parse.quote(branch, safe='')}"
                )
            )
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return None
            raise
        return {
            "sha": commit.get("sha"),
            "branch": branch,
            "html_url": commit.get("html_url"),
            "message": commit.get("commit", {}).get("message", ""),
            "date": commit.get("commit", {}).get("committer", {}).get("date", ""),
        }

    def config(self, owner, repo, ref, root, raw_ref=False):
        import io
        import tarfile
        from pathlib import PurePosixPath

        # Config comparison is only meaningful for sources with an explicit
        # sourceRoot; don't download an archive just to look for a root config.
        if not root:
            return None
        escaped = urllib.parse.quote(ref, safe="")
        url = (
            f"https://github.com/{owner}/{repo}/archive/{escaped}.tar.gz"
            if raw_ref
            else f"https://github.com/{owner}/{repo}/archive/refs/tags/{escaped}.tar.gz"
        )
        wanted = PurePosixPath(root.lstrip("/")) / "config.json"
        with tarfile.open(fileobj=io.BytesIO(self.get(url)), mode="r:gz") as tar:
            for member in tar.getmembers():
                if not member.isfile():
                    continue
                parts = PurePosixPath(member.name).parts
                if (
                    PurePosixPath(*parts[1:]) if len(parts) > 1 else PurePosixPath()
                ) != wanted:
                    continue
                stream = tar.extractfile(member)
                if stream is None:
                    return None
                value = json.loads(stream.read())
                return value if isinstance(value, dict) else None
        return None


def hash_for(owner, repo, revision, raw_ref=False):
    escaped = urllib.parse.quote(revision, safe="")
    url = (
        f"https://github.com/{owner}/{repo}/archive/{escaped}.tar.gz"
        if raw_ref
        else f"https://github.com/{owner}/{repo}/archive/refs/tags/{escaped}.tar.gz"
    )
    got = subprocess.run(
        ["nix-prefetch-url", "--unpack", "--type", "sha256", url],
        check=True,
        capture_output=True,
        text=True,
    )
    b32 = next(
        (
            x.strip()
            for x in got.stdout.splitlines()
            if re.fullmatch(r"[0-9a-df-np-sv-z]{52}", x.strip())
        ),
        None,
    )
    if not b32:
        raise RuntimeError(f"Could not read hash for {owner}/{repo}@{revision}")
    return subprocess.run(
        ["nix", "hash", "to-sri", "--type", "sha256", b32],
        check=True,
        capture_output=True,
        text=True,
    ).stdout.strip()


def summarize(old, new):
    if old is None and new is None:
        return ["No sourceRoot config.json in either release."]
    if old is None:
        return ["A sourceRoot config.json was added."]
    if new is None:
        return ["The sourceRoot config.json was removed."]
    added = sorted(set(new) - set(old))
    removed = sorted(set(old) - set(new))
    changed = sorted(k for k in set(old) & set(new) if old[k] != new[k])
    lines = []
    if added:
        lines.append("Added defaults: " + ", ".join(added))
    if removed:
        lines.append("Removed defaults: " + ", ".join(removed))
    if changed:
        lines.append("Changed defaults: " + ", ".join(changed))
    return lines or ["No default config keys or values changed."]


def inspect(path, source, gh):
    active = mask(source)
    pairs = brace_pairs(active)
    updates = []
    skipped = []
    for call in FETCH.finditer(active):
        opening = active.find("{", call.start(), call.end())
        closing = next((b for a, b in pairs if a == opening), None)
        rel = str(path.relative_to(ROOT))
        if closing is None:
            skipped.append(f"{rel}: unmatched fetchFromGitHub block")
            continue
        body = source[opening + 1 : closing]
        fields = {k: p.search(body) for k, p in FIELDS.items()}
        owner = fields["owner"].group(1) if fields["owner"] else None
        repo = fields["repo"].group(1) if fields["repo"] else None
        h = fields["hash"] or fields["sha256"]
        rev = fields["tag"] or fields["rev"]
        expr = source[call.end() : closing]
        uses_ver = bool(
            re.search(r"\brev[ \t]*=[ \t]*finalAttrs\.version[ \t]*;", expr)
        )
        if not (owner and repo and h and (rev or uses_ver)):
            skipped.append(f"{rel}: non-literal GitHub source fields")
            continue
        if SUBMODULE.search(body):
            skipped.append(f"{rel}: {owner}/{repo} uses submodules")
            continue
        enclosing = [(a, b) for a, b in pairs if a < opening and b > closing]
        parent = ""
        parent_offset = 0
        if enclosing:
            a, b = min(enclosing, key=lambda x: x[1] - x[0])
            parent_offset = a + 1
            parent = source[parent_offset:b]
        ver = VERSION.search(parent)
        ver_span = (
            (parent_offset + ver.start(2), parent_offset + ver.end(2)) if ver else None
        )
        ver_old = ver.group(2) if ver else None
        if uses_ver and not ver:
            skipped.append(f"{rel}: {owner}/{repo} has no literal version")
            continue
        current = ver.group(2) if uses_ver and ver else (rev.group(1) if rev else "")
        # A quoted Nix interpolation is not a literal Git ref. Treating
        # rev = "${version}" as a ref makes the archive lookup request
        # /archive/${version}.tar.gz, which fails with a misleading 404.
        if "${" in current:
            skipped.append(
                f"{rel}: {owner}/{repo} uses a dynamic Nix revision ({current}); only literal refs can be checked."
            )
            continue
        release = gh.release(owner, repo)
        if release is None:
            commit = gh.latest_commit(owner, repo)
            if not commit or not isinstance(commit.get("sha"), str):
                skipped.append(
                    f"{rel}: {owner}/{repo} has no release or default-branch commit."
                )
                continue
            latest = commit["sha"]
            kind = "commit"
            if current.lower() == latest.lower() or (
                re.fullmatch(r"[0-9a-fA-F]{7,40}", current)
                and latest.lower().startswith(current.lower())
            ):
                continue
            release = {
                "tag_name": latest,
                "name": "Default-branch commit",
                "html_url": commit.get("html_url"),
                "published_at": commit.get("date", ""),
                "body": f"Default branch {commit['branch']} latest commit ({commit.get('date', '')}):\n\n{commit.get('message', '')}",
            }
        else:
            if not TAG.fullmatch(current):
                skipped.append(
                    f"{rel}: {owner}/{repo} is commit-pinned while releases exist; automatic commit updates are only used when no release is published."
                )
                continue
            latest = release.get("tag_name")
            if not isinstance(latest, str) or not TAG.fullmatch(latest):
                skipped.append(
                    f"{rel}: {owner}/{repo} has a non-stable latest release tag."
                )
                continue
            kind = "release"
            if latest == current:
                continue
        new_version = None
        version_span = None
        if kind == "commit":
            if uses_ver:
                new_version = latest
                version_span = ver_span
            elif ver and (
                ver.group(2) == current
                or (current.startswith("v") and current[1:] == ver.group(2))
            ):
                new_version = latest
                version_span = ver_span
        elif uses_ver:
            new_version = latest
            version_span = ver_span
        elif ver:
            old_version = ver.group(2)
            if old_version == current:
                new_version = latest
            elif current.startswith("v") and current[1:] == old_version:
                new_version = latest[1:] if latest.startswith("v") else latest
            else:
                skipped.append(
                    f"{rel}: {owner}/{repo} has a separate version value; skipped to avoid a stale version."
                )
                continue
            version_span = ver_span
        root = SOURCE_ROOT.search(parent)
        updates.append(
            dict(
                path=path,
                call=call.start(),
                opening=opening,
                closing=closing,
                owner=owner,
                repo=repo,
                current=current,
                latest=latest,
                kind=kind,
                hash=hash_for(owner, repo, latest, raw_ref=(kind == "commit")),
                hash_field="hash" if fields["hash"] else "sha256",
                rev_field="tag" if fields["tag"] else "rev",
                uses_version=uses_ver,
                new_version=new_version,
                version_span=version_span,
                version_old=ver_old,
                release=release,
                source_root=root.group(1).lstrip("/") if root else "",
            )
        )
    return updates, skipped


def apply(source, updates):
    edits = {}
    for u in updates:
        start, end = u["opening"] + 1, u["closing"]
        body = source[start:end]
        local = []
        if not u["uses_version"]:
            field = u["rev_field"]
            rx = re.compile(r"(?m)^([ \t]*)" + field + r'([ \t]*=[ \t]*)"[^"]+";')
            matches = list(rx.finditer(body))
            if len(matches) != 1:
                continue
            m = matches[0]
            attr = "rev" if u["kind"] == "commit" and field == "tag" else field
            local.append(
                (
                    start + m.start(),
                    start + m.end(),
                    m.group(1) + attr + m.group(2) + '"' + u["latest"] + '";',
                )
            )
        rx = re.compile(r"(?m)^([ \t]*" + u["hash_field"] + r'[ \t]*=[ \t]*")[^"]+(";)')
        m = rx.search(body)
        if m is None:
            continue
        local.append(
            (start + m.start(), start + m.end(), m.group(1) + u["hash"] + m.group(2))
        )
        if u["version_span"]:
            a, b = u["version_span"]
            if source[a:b] != u["version_old"]:
                raise RuntimeError(
                    f"version span for {u['owner']}/{u['repo']} does not match source"
                )
            local.append((a, b, u["new_version"]))
        for a, b, text in local:
            if (a, b) in edits and edits[(a, b)] != text:
                raise RuntimeError(f"conflicting edits for {u['owner']}/{u['repo']}")
            edits[(a, b)] = text
    last_start = len(source)
    for (a, b), text in sorted(
        edits.items(), key=lambda item: item[0][0], reverse=True
    ):
        if b > last_start:
            raise RuntimeError("overlapping edits")
        source = source[:a] + text + source[b:]
        last_start = a
    return source


def source_release_entries(u):
    release = u.get("release") or {}
    tag = release.get("tag_name") or u["latest"]
    name = release.get("name") or (
        "Default-branch commit" if u["kind"] == "commit" else tag
    )
    return [
        {
            "tag": tag,
            "name": name,
            "url": release.get("html_url") or "",
            "published_at": release.get("published_at") or "",
            "body": (release.get("body") or "").strip(),
        }
    ]


def build_source_analysis(api, u, repo_context, installed_extensions):
    item = {
        "name": f"{u['path']} ({u['owner']}/{u['repo']})",
        "provider": "github",
        "owner": u["owner"],
        "repo": u["repo"],
        "old_rev": u.get("old_ref") or u["current"],
        "new_rev": u["latest"],
        "added": False,
        "removed": False,
        "releases": source_release_entries(u),
    }
    try:
        analysis = audit_lib.analyse_input(
            api,
            item,
            repo_context=repo_context,
            installed_extensions=installed_extensions,
        )
    except Exception as exc:  # noqa: BLE001 - keep the update report even if auditing fails
        analysis = audit_lib.failed_analysis(item, exc)
    for line in u.get("config") or []:
        analysis["notes"].append(
            "sourceRoot `config.json`: " + audit_lib.sanitize_inline_markdown(str(line))
        )
    return analysis


def comment_on_pr(pr_number: int) -> int:
    repo = os.environ.get("GITHUB_REPOSITORY")
    report_path = os.environ.get("NIX_SOURCE_PR_BODY")
    if not repo or not report_path:
        print(
            "GITHUB_REPOSITORY and NIX_SOURCE_PR_BODY are required for --comment-pr.",
            file=sys.stderr,
        )
        return 1
    path = Path(report_path)
    if not path.is_file():
        print(f"Saved audit report not found at {path}.", file=sys.stderr)
        return 1
    api = audit_lib.Api(os.environ.get("GITHUB_TOKEN", ""))
    try:
        audit_lib.post_or_update_pr_comment(
            api,
            repo,
            pr_number,
            audit_lib.truncate_for_comment(path.read_text(encoding="utf-8")),
            marker=SOURCE_AUDIT_MARKER,
        )
    except audit_lib.HttpFailure as exc:
        print(f"Failed to post PR comment: HTTP {exc.status}", file=sys.stderr)
        return 1
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--comment-pr",
        type=int,
        metavar="NUMBER",
        help="Post or update the saved audit report on this PR number",
    )
    args = parser.parse_args()
    if args.comment_pr is not None:
        return comment_on_pr(args.comment_pr)

    gh = GitHub()
    audit_api = audit_lib.Api(os.environ.get("GITHUB_TOKEN", ""))
    updates = []
    skipped = []
    tracked = subprocess.run(
        ["git", "ls-files", "-z", "--", "*.nix"],
        cwd=ROOT,
        check=True,
        capture_output=True,
    ).stdout
    files = [ROOT / Path(name.decode()) for name in tracked.split(bytes([0])) if name]
    for path in sorted(files):
        old = path.read_text()
        found, notes = inspect(path, old, gh)
        skipped.extend(notes)
        if not found:
            continue
        new = apply(old, found)
        if new == old:
            continue
        path.write_text(new)
        for u in found:
            old_ref = u["current"]
            if u["kind"] == "commit":
                old_ref = audit_lib.resolve_github_commit(
                    audit_api, u["owner"], u["repo"], old_ref
                )
            config_lines = []
            if u["source_root"]:
                try:
                    config_lines = summarize(
                        gh.config(
                            u["owner"],
                            u["repo"],
                            old_ref,
                            u["source_root"],
                            raw_ref=(u["kind"] == "commit"),
                        ),
                        gh.config(
                            u["owner"],
                            u["repo"],
                            u["latest"],
                            u["source_root"],
                            raw_ref=(u["kind"] == "commit"),
                        ),
                    )
                except Exception as exc:  # noqa: BLE001 - auditing is advisory
                    config_lines = [
                        f"Could not compare sourceRoot config.json: {type(exc).__name__}"
                    ]
            updates.append(
                {
                    **u,
                    "path": str(path.relative_to(ROOT)),
                    "old_ref": old_ref,
                    "config": config_lines,
                }
            )

    analyses = []
    repo_context = {"keywords": [], "nix_texts": {}}
    installed_extensions: set[str] = set()
    if updates:
        repo_context = audit_lib.scan_repo_context(ROOT)
        installed_extensions = audit_lib.installed_vicinae_extensions(ROOT)
    for u in updates:
        analyses.append(
            build_source_analysis(audit_api, u, repo_context, installed_extensions)
        )
    if analyses:
        ai_summary, ai_note = audit_lib.generate_ai_summary(
            analyses,
            [],
            repo_context,
            audit_scope="a weekly pinned GitHub source update pull request",
            item_noun="pinned source",
            item_label="source",
        )
    else:
        ai_summary, ai_note = None, None
    extra_sections = []
    if skipped:
        extra_sections.append(
            "### Skipped pins\n\n"
            + "\n".join(
                f"- {audit_lib.sanitize_inline_markdown(str(x))}" for x in skipped
            )
        )
    text = audit_lib.render_report(
        analyses,
        [],
        repo_context,
        ai_summary,
        ai_note,
        marker=SOURCE_AUDIT_MARKER,
        title="Pinned GitHub source update audit",
        empty_message="No newer stable releases or default-branch commits found for monitored GitHub sources.",
        extra_sections=extra_sections,
    )
    if p := os.environ.get("GITHUB_STEP_SUMMARY"):
        if len(text.encode("utf-8")) <= audit_lib.MAX_REPORT_FILE_BYTES:
            with open(p, "a", encoding="utf-8") as out:
                out.write(text)
        else:
            print(
                "Report too large for job summary; see the PR body/comment.",
                file=sys.stderr,
            )
    if (p := os.environ.get("NIX_SOURCE_PR_BODY")) and updates:
        Path(p).write_text(
            audit_lib.truncate_for_comment(text), encoding="utf-8"
        )
    print(text)
    if updates:
        print(f"Found {len(updates)} GitHub source update(s).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
