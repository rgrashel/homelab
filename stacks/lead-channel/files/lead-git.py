#!/usr/bin/env python3
"""Local worktrees for the lead GitHub MCP. All network Git runs as the installation."""
import base64
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

HOME = Path.home()
TOKEN = HOME / ".config/ground-control-lead/bin/gh-app-token"
KEY = HOME / ".config/github-apps/ground-control-app.pem"
ROOT = HOME / "repos" / sys.argv[1]
PATH = {"type": "string", "description": f"Checkout path. Relative paths are under {ROOT}. Existing worktrees under ~/projects are supported."}
BRANCH = {"type": "string", "description": "Branch name, including slashes if needed."}


def tool(name, description, required, **properties):
    return dict(name=name, description=description, inputSchema=dict(
        type="object", properties=properties, required=[required], additionalProperties=False))


TOOLS = [
    tool("git_clone", "Clone a Shirelto repository as the GitHub App. Returns a local working directory. Optional branch selects an existing branch.",
         "repo", repo={"type": "string", "description": "Repository name, shirelto/name or GitHub URL."},
         path=PATH, branch=BRANCH),
    tool("git_fetch", "Fetch remote branches as the GitHub App into origin/* without changing local files or merging.",
         "path", path=PATH),
    tool("git_push", "Push committed HEAD as the GitHub App. Defaults to the current branch. Use the returned head with GitHub create_pull_request. No force push, deletes or pushes to the default branch.",
         "path", path=PATH, branch=BRANCH, dry_run={"type": "boolean", "description": "Check push negotiation without updating GitHub."}),
]


def repository(value):
    match = re.fullmatch(r"(?:(?:https://github\.com/|git@github\.com:|ssh://git@github\.com/)?shirelto/)?([A-Za-z0-9_.-]+?)(?:\.git)?", value, re.I)
    if not match or not match[1].strip("."):
        raise ValueError("Expected a repository in the shirelto organization.")
    return match[1]


def checkout(value):
    p = (ROOT / Path(value).expanduser()).resolve()
    if not any(base in p.parents for base in (ROOT, HOME / "projects", HOME / "ground-control-lead")):
        raise ValueError(f"Choose a checkout under {ROOT}, ~/projects or ~/ground-control-lead.")
    return p


def run(name, args):
    schema = next((t["inputSchema"] for t in TOOLS if t["name"] == name), None)
    if not schema or not isinstance(args, dict) or not (set(schema["required"]) <= args.keys() <= schema["properties"].keys()):
        raise ValueError("Check tool name and arguments.")
    for k, v in args.items():
        if not (type(v) is bool if k == "dry_run" else isinstance(v, str) and v and "\x00" not in v):
            raise ValueError(f"Invalid {k}.")
    with tempfile.TemporaryDirectory(prefix="lead-git-") as tmp:
        # No user login, .netrc, Git config, SSH agent, hooks or inherited credential variables.
        env = dict(HOME=tmp, PATH="/usr/bin:/bin", LC_ALL="C", GIT_CONFIG_NOSYSTEM="1",
                   GIT_CONFIG_GLOBAL="/dev/null", GIT_TERMINAL_PROMPT="0", GIT_ALLOW_PROTOCOL="https")
        def git(*cmd, cwd=tmp, network=False, stdin=None):
            child = env.copy()
            if network:
                child.update(GIT_CONFIG_COUNT="1", GIT_CONFIG_KEY_0="http.https://github.com/.extraHeader",
                             GIT_CONFIG_VALUE_0=header)
            proc = subprocess.run(["git", "-c", "core.hooksPath=/dev/null", "-c", "http.followRedirects=false", *cmd],
                                  cwd=cwd, env=child, input=stdin, capture_output=True, text=True, timeout=180)
            if proc.returncode:
                for reason in ("non-fast-forward", "fetch first", "protected branch", "Repository not found",
                               "Authentication failed", "Permission denied", "remote rejected", "not a git repository",
                               "Remote branch", "invalid branch name", "403"):
                    if reason.lower() in proc.stderr.lower():
                        raise ValueError(f"git {cmd[0]} failed ({reason}).")
                raise ValueError(f"git {cmd[0]} failed. Check the checkout, branch and App access.")
            return proc.stdout.strip()

        branch = args.get("branch")
        if branch:
            git("check-ref-format", "refs/heads/" + branch)
            if branch.startswith("-"):
                raise ValueError("Invalid branch name.")
        if name == "git_clone":
            repo = repository(args["repo"])
            path = checkout(args.get("path", repo))
            if path.exists():
                raise ValueError(f"{path} already exists. Use git_fetch or specify a new path.")
        else:
            path = checkout(args["path"])
            if not (path / ".git").exists():
                raise ValueError("Select the top directory of a Git checkout.")
            origin = git("config", "--get", "remote.origin.url", cwd=path)
            if "/" not in origin or origin.lower().startswith("shirelto/"):
                raise ValueError("Expected a GitHub origin for the shirelto organization.")
            repo = repository(origin)
            if name == "git_push":
                branch = branch or git("symbolic-ref", "--short", "HEAD", cwd=path)
                git("check-ref-format", "refs/heads/" + branch)
                sha = git("rev-parse", "--verify", "HEAD^{commit}", cwd=path)
        url = f"https://github.com/shirelto/{repo}.git"
        # Reuse the installed App helper. Its stdout is private and never part of an MCP result.
        token = subprocess.run([TOKEN], env=dict(env, GC_APP_KEY=str(KEY), XDG_CACHE_HOME=str(HOME/".cache")),
                               capture_output=True, check=True, timeout=30).stdout.strip()
        if not token:
            raise ValueError("Empty GitHub App credential.")
        header = "Authorization: Basic " + base64.b64encode(b"x-access-token:" + token).decode()
        result = dict(path=str(path), repo="shirelto/" + repo)
        if name == "git_clone":
            path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
            # Only new clones receive a bot author. Never touch the user's Git configuration.
            git("clone", "--quiet", "--config", "user.name=ground-control-app[bot]",
                "--config", "user.email=334292235+ground-control-app[bot]@users.noreply.github.com",
                "--config", "credential.helper=", "--config", "credential.https://github.com.helper=",
                "--config", "credential.interactive=false", *(["--branch", branch] if branch else []),
                "--", url, str(path), network=True)
            result.update(branch=git("rev-parse", "--abbrev-ref", "HEAD", cwd=path),
                          commit=git("rev-parse", "HEAD", cwd=path))
            return result

        # Authenticated commands use a fresh bare repo, never a checkout's config, hooks or URL rewrites.
        objects = Path(git("rev-parse", "--path-format=absolute", "--git-path", "objects", cwd=path))
        git("init", "--bare", "--quiet", tmp)
        env["GIT_OBJECT_DIRECTORY"] = str(objects)
        if name == "git_fetch":
            git("fetch", "--quiet", "--no-tags", url, "+refs/heads/*:refs/remotes/origin/*", network=True)
            refs = [row for row in git("for-each-ref", "--format=update %(refname) %(objectname)",
                                       "refs/remotes/origin/").splitlines()
                    if not row.startswith("update refs/remotes/origin/HEAD ")]
            git("update-ref", "--no-deref", "--stdin", cwd=path, stdin="\n".join(refs) + "\n")
            return dict(result, fetched=len(refs))
        default = git("ls-remote", "--symref", url, "HEAD", network=True)
        base = re.search(r"^ref: refs/heads/(.+)\tHEAD$", default, re.M)
        if not base or branch == base[1]:
            raise ValueError("Push a topic branch for a pull request. The default branch is protected here.")
        dry = args.get("dry_run", False)
        git("push", "--porcelain", *(["--dry-run"] if dry else []), url, f"{sha}:refs/heads/{branch}", network=True)
        return dict(result, head=branch, base=base[1], commit=sha, dry_run=dry)


def dispatch(req):
    method, params = req.get("method"), req.get("params", {})
    if method == "initialize":
        version = params.get("protocolVersion")
        return dict(protocolVersion=version if version in ("2024-11-05","2025-03-26","2025-06-18","2025-11-25") else "2025-11-25",
                    capabilities={"tools": {}}, serverInfo={"name": "lead-git", "version": "1.0.0"})
    if method == "ping":
        return {}
    if method == "tools/list":
        return {"tools": TOOLS}
    if method != "tools/call":
        return None
    try:
        result = run(params.get("name"), params.get("arguments", {}))
        return {"content": [{"type": "text", "text": json.dumps(result)}]}
    except ValueError as e:
        error = str(e)
    except subprocess.TimeoutExpired:
        error = "Git operation timed out. Check the remote state before retrying."
    except (OSError, subprocess.CalledProcessError):
        error = "Check the GitHub App helper, repository and local filesystem access."
    return {"isError": True, "content": [{"type": "text", "text": error}]}


if __name__ == "__main__":
    os.umask(0o077)
    for line in sys.stdin:
        try:
            request = json.loads(line)
            if "id" not in request:
                continue
            output = dispatch(request)
            response = dict(jsonrpc="2.0", id=request["id"])
            if output is None:
                response["error"] = dict(code=-32601, message="Method not found")
            else:
                response["result"] = output
        except Exception:
            response = dict(jsonrpc="2.0", id=None, error=dict(code=-32600, message="Invalid request"))
        print(json.dumps(response), flush=True)
