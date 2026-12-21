#!/usr/bin/env python3
"""Audit a flake.lock bump and report config-relevant upstream changes.

Runs deterministic checks for every changed input (GitHub and Codeberg),
including release notes, commit summaries, Nix modules, config schemas and
Vicinae extension manifests. Optionally asks Gemini, NVIDIA NIM or OpenRouter
to summarise the public upstream digest. Never edits repository files.
Shared report, safe-Markdown and LLM helpers live in `config_audit_lib.py`.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import urllib.parse
from pathlib import Path

from config_audit_lib import (
    FLAKE_LOCK_MARKER,
    MAX_REPORT_FILE_BYTES,
    Api,
    HttpFailure,
    analyse_input,
    failed_analysis,
    generate_ai_summary,
    installed_vicinae_extensions,
    log,
    post_or_update_pr_comment,
    render_report,
    scan_repo_context,
    truncate_for_comment,
)

ROOT = Path(__file__).resolve().parents[2]
MARKER = FLAKE_LOCK_MARKER


# ---------------------------------------------------------------------------
# Lockfile parsing


def resolve_root_input(lock: dict, name: str):
    nodes = lock.get("nodes") or {}
    root = nodes.get("root") or {}
    value = (root.get("inputs") or {}).get(name)
    if isinstance(value, str):
        return value, nodes.get(value) or {}
    if isinstance(value, list):
        node_key = "root"
        node = root
        for part in value:
            nxt = (node.get("inputs") or {}).get(part)
            if not isinstance(nxt, str):
                return node_key, {}
            node_key = nxt
            node = nodes.get(nxt) or {}
        return node_key, node
    return None, {}


def lock_signature(node: dict):
    locked = node.get("locked") or {}
    return (
        locked.get("type"),
        locked.get("owner"),
        locked.get("repo"),
        locked.get("url"),
        locked.get("rev"),
        locked.get("ref"),
        locked.get("narHash"),
    )


def describe_source(locked: dict):
    kind = locked.get("type")
    if kind == "github":
        return "github", locked.get("owner") or "", locked.get("repo") or ""
    if kind == "git":
        url = locked.get("url") or ""
        parsed = urllib.parse.urlparse(url)
        host = (parsed.hostname or "").lower()
        parts = [p for p in parsed.path.strip("/").split("/") if p]
        if host == "codeberg.org" and len(parts) >= 2:
            return "codeberg", parts[0], parts[1].removesuffix(".git")
        if host == "github.com" and len(parts) >= 2:
            return "github", parts[0], parts[1].removesuffix(".git")
        return "git", host, "/".join(parts)
    if kind == "tarball":
        url = locked.get("url") or ""
        parsed = urllib.parse.urlparse(url)
        host = (parsed.hostname or "").lower()
        parts = [p for p in parsed.path.strip("/").split("/") if p]
        if host.endswith("nixos.org") and any(
            "unstable" in p or "nixpkgs" in p for p in parts
        ):
            return "tarball", "NixOS", "nixpkgs unstable channel"
        return "tarball", host, parts[-1] if parts else "tarball"
    return kind or "unknown", "", ""


def changed_inputs(old_lock: dict, new_lock: dict):
    old_nodes = old_lock.get("nodes") or {}
    new_nodes = new_lock.get("nodes") or {}
    old_root = (old_nodes.get("root") or {}).get("inputs") or {}
    new_root = (new_nodes.get("root") or {}).get("inputs") or {}
    names = sorted(set(old_root) | set(new_root))
    changed = []
    covered_old: set[str] = set()
    covered_new: set[str] = set()
    for name in names:
        old_key, old_node = resolve_root_input(old_lock, name)
        new_key, new_node = resolve_root_input(new_lock, name)
        if old_key:
            covered_old.add(old_key)
        if new_key:
            covered_new.add(new_key)
        old_sig = lock_signature(old_node) if old_node else None
        new_sig = lock_signature(new_node) if new_node else None
        if old_sig == new_sig and old_node and new_node:
            continue
        old_locked = (old_node or {}).get("locked") or {}
        new_locked = (new_node or {}).get("locked") or {}
        provider, owner, repo = describe_source(new_locked or old_locked)
        changed.append(
            {
                "name": name,
                "provider": provider,
                "owner": owner,
                "repo": repo,
                "old_rev": old_locked.get("rev") or "",
                "new_rev": new_locked.get("rev") or "",
                "old_locked": old_locked,
                "new_locked": new_locked,
                "added": not old_node,
                "removed": not new_node,
            }
        )

    # Nested/transitive nodes not represented by a direct root input.
    transitive = []
    for key in sorted(set(old_nodes) & set(new_nodes)):
        if key == "root" or key in covered_old or key in covered_new:
            continue
        old_node = old_nodes.get(key) or {}
        new_node = new_nodes.get(key) or {}
        if lock_signature(old_node) == lock_signature(new_node):
            continue
        old_locked = old_node.get("locked") or {}
        new_locked = new_node.get("locked") or {}
        if not old_locked and not new_locked:
            continue
        provider, owner, repo = describe_source(new_locked or old_locked)
        transitive.append(
            {
                "name": f"transitive:{key}",
                "provider": provider,
                "owner": owner,
                "repo": repo,
                "old_rev": old_locked.get("rev") or "",
                "new_rev": new_locked.get("rev") or "",
                "old_locked": old_locked,
                "new_locked": new_locked,
                "added": False,
                "removed": False,
            }
        )
    return changed, transitive


# ---------------------------------------------------------------------------
# GitHub PR integration


def github_pr_lockfiles(api: Api, repo: str, pr_number: int):
    pr = api.get_json(f"https://api.github.com/repos/{repo}/pulls/{pr_number}")
    base_sha = ((pr.get("base") or {}).get("sha")) or ""
    head_sha = ((pr.get("head") or {}).get("sha")) or ""
    if not base_sha or not head_sha:
        raise RuntimeError("PR response did not include base/head SHAs")

    def fetch_lock(sha: str):
        url = f"https://api.github.com/repos/{repo}/contents/flake.lock?ref={sha}"
        text = api.get_text(
            url, headers={"Accept": "application/vnd.github.raw+json"}
        )
        if text is None:
            raise RuntimeError(f"Could not fetch flake.lock at {sha}")
        return json.loads(text)

    return fetch_lock(base_sha), fetch_lock(head_sha)


# ---------------------------------------------------------------------------
# Main


def load_lock_from_git(rev: str) -> dict:
    out = subprocess.check_output(
        ["git", "-C", str(ROOT), "show", f"{rev}:flake.lock"], text=True
    )
    return json.loads(out)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pr", type=int, help="GitHub PR number to audit and comment on")
    parser.add_argument("--base-lockfile", type=Path, help="Override old flake.lock path")
    parser.add_argument("--head-lockfile", type=Path, help="Override new flake.lock path")
    parser.add_argument("--repo-root", type=Path, default=ROOT)
    parser.add_argument("--output", type=Path, help="Write the Markdown report to this path")
    parser.add_argument("--no-llm", action="store_true", help="Do not call an LLM provider")
    parser.add_argument("--no-comment", action="store_true", help="Do not post/update PR comment")
    args = parser.parse_args()

    github_token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    api = Api(github_token)

    try:
        if args.base_lockfile:
            old_lock = json.loads(args.base_lockfile.read_text(encoding="utf-8"))
        elif args.pr and os.environ.get("GITHUB_REPOSITORY") and not args.head_lockfile:
            old_lock = None  # Fetched together with the PR head lockfile below.
        else:
            old_lock = load_lock_from_git("HEAD^")
        if args.head_lockfile:
            new_lock = json.loads(args.head_lockfile.read_text(encoding="utf-8"))
        elif args.pr and os.environ.get("GITHUB_REPOSITORY"):
            old_lock, new_lock = github_pr_lockfiles(
                api, os.environ["GITHUB_REPOSITORY"], args.pr
            )
        else:
            new_lock = json.loads((args.repo_root / "flake.lock").read_text(encoding="utf-8"))
    except Exception as exc:  # noqa: BLE001
        log(f"Failed to load lockfiles: {exc}")
        return 1

    repo_context = scan_repo_context(args.repo_root)
    installed_extensions = installed_vicinae_extensions(args.repo_root)
    changed, transitive = changed_inputs(old_lock, new_lock)
    analyses: list[dict] = []
    for item in changed:
        log(f"Auditing {item['name']} ({item['provider']} {item['owner']}/{item['repo']})...")
        try:
            analyses.append(
                analyse_input(
                    api,
                    item,
                    repo_context=repo_context,
                    installed_extensions=installed_extensions,
                )
            )
        except Exception as exc:  # noqa: BLE001 - keep auditing other inputs
            analyses.append(failed_analysis(item, exc))

    if args.no_llm:
        ai_summary, ai_note = None, None
    else:
        ai_summary, ai_note = generate_ai_summary(analyses, transitive, repo_context)

    report = render_report(analyses, transitive, repo_context, ai_summary, ai_note)
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(report, encoding="utf-8")
    summary_path = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary_path and len(report.encode("utf-8")) <= MAX_REPORT_FILE_BYTES:
        with open(summary_path, "a", encoding="utf-8") as out:
            out.write(report)
    elif summary_path:
        log("Report too large for job summary; keeping it in the PR comment only.")

    if not (args.output or summary_path):
        print(report)

    if args.pr and not args.no_comment:
        repo = os.environ.get("GITHUB_REPOSITORY")
        if not repo:
            log("GITHUB_REPOSITORY is not set; skipping PR comment.")
        else:
            try:
                post_or_update_pr_comment(api, repo, args.pr, truncate_for_comment(report))
            except HttpFailure as exc:
                log(f"Failed to post PR comment: HTTP {exc.status}")
                return 1
    log(f"Config audit report generated ({len(report)} chars).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
