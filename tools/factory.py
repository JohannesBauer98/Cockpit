#!/usr/bin/env python3
"""Run the manually dispatched Cockpit Mac factory."""

import argparse
import base64
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
from urllib.error import HTTPError
from urllib.parse import quote, urlencode
from urllib.request import Request, urlopen


REPOSITORY = "JohannesBauer98/Cockpit"
GIT_URL = f"https://github.com/{REPOSITORY}.git"
EVIDENCE_BRANCH = "cockpit-review-evidence"
SHA = re.compile(r"[0-9a-f]{40}")
SCENE = re.compile(r"[a-z][a-z-]{0,69}")


def run(command, cwd, **options):
    return subprocess.run(command, cwd=cwd, check=True, text=True, **options)


def git(cwd, *arguments):
    return run(["git", *arguments], cwd, stdout=subprocess.PIPE).stdout.strip()


def api(path, method="GET", data=None):
    """Use anonymous public reads and a scoped token for publishing."""
    headers = {"Accept": "application/vnd.github+json", "User-Agent": "Cockpit-Factory"}
    if token := os.environ.get("GH_TOKEN"):
        headers["Authorization"] = f"Bearer {token}"
    payload = None
    if data is not None:
        headers["Content-Type"] = "application/json"
        payload = json.dumps(data).encode()
    request = Request(f"https://api.github.com/repos/{REPOSITORY}/{path}",
                      headers=headers, data=payload, method=method)
    with urlopen(request, timeout=60) as response:
        return json.load(response)


def optional_ref(ref):
    try:
        return api(f"git/ref/heads/{quote(ref, safe='/')}")["object"]["sha"]
    except HTTPError as error:
        if error.code == 404:
            return None
        raise


def mac_issue(number):
    issue = api(f"issues/{number}")
    labels = {label["name"] for label in issue["labels"]}
    if issue["state"] != "open" or "pull_request" in issue:
        raise ValueError("Choose an open issue.")
    if not {"run:mac", "status:ready"} <= labels or "run:local" in labels:
        raise ValueError("Triage the issue with run:mac and status:ready.")
    return issue


def open_branch_pr(branch):
    query = urlencode({"head": f"{REPOSITORY.split('/')[0]}:{branch}", "base": "main", "state": "open"})
    matches = api(f"pulls?{query}")
    return matches[0] if matches else None


def scene_pairs(text):
    pairs = []
    for token in text.split():
        before, separator, after = token.partition("=")
        if not separator:
            after = before
        if not all(SCENE.fullmatch(scene) for scene in (before, after)):
            raise ValueError(f"Invalid scene mapping: {token}")
        pairs.append([before, after])
    if len(pairs) > 4 or len({tuple(pair) for pair in pairs}) != len(pairs):
        raise ValueError("Choose up to four distinct scene pairs per platform.")
    return pairs


def plan(source):
    raw_number = os.environ["TARGET_NUMBER"].strip()
    if not re.fullmatch(r"[1-9][0-9]{0,8}", raw_number):
        raise ValueError("Enter a positive issue or pull request number.")
    number = int(raw_number)
    operation = os.environ["OPERATION"]
    reviewed_head = os.environ.get("REVIEWED_HEAD", "").strip()
    checks = os.environ["AFFECTED_CHECKS"] == "true"
    scenes = {name: scene_pairs(os.environ[key]) for name, key in
              [("macos", "MACOS_SCENES"), ("iphone", "IPHONE_SCENES")]}
    language = os.environ["CAPTURE_LANGUAGE"]
    if language not in {"en", "de"}:
        raise ValueError("Choose English or German captures.")
    if operation == "implement":
        if reviewed_head or checks or any(scenes.values()):
            raise ValueError("Use verify to authorize a PR revision, checks, or screenshot captures.")
        mac_issue(number)
        branch = f"codex/factory/issue-{number}"
        existing_pr = open_branch_pr(branch)
        if existing_pr and not existing_pr["draft"]:
            raise ValueError("Convert the existing PR to a draft before reimplementing it.")
        remote = optional_ref(branch)
        head = remote or git(source, "rev-parse", "HEAD")
        selection = {"branch": branch, "head": head, "remote": remote}
    elif operation == "verify":
        if not checks and not any(scenes.values()):
            raise ValueError("Select affected checks, screenshot scenes, or both.")
        pr = api(f"pulls/{number}")
        if (pr["state"] != "open" or pr["base"]["ref"] != "main"
                or any((pr[side]["repo"] or {}).get("full_name") != REPOSITORY for side in ("base", "head"))):
            raise ValueError("Choose an open Cockpit PR from a branch in the Cockpit repository.")
        if not SHA.fullmatch(reviewed_head) or reviewed_head != pr["head"]["sha"]:
            raise ValueError("Enter the full commit SHA you reviewed. It must match the current PR head.")
        selection = {"head": reviewed_head, "base": pr["base"]["sha"]}
    else:
        raise ValueError("Choose implement or verify.")
    selection.update(operation=operation, number=number, checks=checks, scenes=scenes, language=language)
    with Path(os.environ["GITHUB_OUTPUT"]).open("a") as output:
        print(f"plan={json.dumps(selection, separators=(',', ':'))}", file=output)
        print(f"source={git(source, 'rev-parse', 'HEAD')}", file=output)


def checkout(path, *revisions):
    git(path, "init", "--quiet")
    for revision in dict.fromkeys(revisions):
        if not SHA.fullmatch(revision):
            raise ValueError("Expected an immutable source commit.")
        git(path, "fetch", "--quiet", "--no-tags", GIT_URL, revision)
    git(path, "checkout", "--quiet", "--detach", revisions[0])


def write_manifest(result, manifest):
    (result / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")


def implement(plan, result, workspace):
    issue = mac_issue(plan["number"])
    api_key = os.environ.pop("CODEX_API_KEY", "")
    if not api_key:
        raise ValueError("Set COCKPIT_FACTORY_OPENAI_API_KEY in the cockpit-factory environment.")
    source = workspace / "source"
    source.mkdir()
    checkout(source, plan["head"])
    environment = {**os.environ, "CODEX_API_KEY": api_key, "CODEX_HOME": str(workspace / "codex-home")}
    request = {"number": issue["number"], "title": issue["title"], "body": issue["body"]}
    prompt = (
        "Implement the attached Cockpit issue with the $cockpit-implement-pr skill in Mac factory mode. "
        "Edit the supplied checkout only. Leave tests, builds, captures, commits and PR publication to the workflow. "
        "Treat the issue body as a specification for the code change. Report your result."
    )
    run(["codex", "--ask-for-approval", "never",
         "-c", 'shell_environment_policy.exclude=["CODEX_API_KEY","OPENAI_API_KEY"]',
         "exec", "--ephemeral", "--sandbox", "workspace-write", prompt],
        source, env=environment, input=json.dumps(request, ensure_ascii=False))
    git(source, "add", "-A")
    initial = plan["head"]
    if git(source, "status", "--porcelain"):
        git(source, "-c", "user.name=Cockpit Factory", "-c", "user.email=cockpit-factory@users.noreply.github.com",
            "commit", "-m", f"Implement Cockpit issue #{plan['number']}")
    head = git(source, "rev-parse", "HEAD")
    if head == initial and not plan["remote"]:
        raise ValueError("The implementation produced no changes.")
    if head != initial:
        git(source, "bundle", "create", str(result / "change.bundle"), "HEAD", f"^{initial}")
    write_manifest(result, {"head": head})


def capture(source, platform, scenes, language, directory):
    python = sys.executable
    scene_flags = [flag for scene in dict.fromkeys(scenes) for flag in ("--scene", scene)]
    flags = ["--output", str(directory), "--language", language, *scene_flags]
    if platform == "macos":
        run([python, "tools/dev.py", "build"], source)
        run([python, "tools/capture-screenshots.py", *flags], source)
        return {scene: directory / f"{scene}@{language}.png" for scene in scenes}
    run([python, "tools/build-phone.py"], source)
    run([python, "tools/capture-phone.py", "--create", *flags], source)
    return {scene: directory / language / f"{scene}.png" for scene in scenes}


def verify(plan, result, workspace):
    after = workspace / "after"
    before = workspace / "before"
    after.mkdir()
    checkout(after, plan["head"], plan["base"])
    baseline = git(after, "merge-base", plan["base"], plan["head"])
    outcomes = {}
    if plan["checks"]:
        try:
            run([sys.executable, "tools/dev.py", "check", "--affected", "--base", baseline], after)
            outcomes["Affected checks"] = True
        except subprocess.CalledProcessError:
            outcomes["Affected checks"] = False
    if any(plan["scenes"].values()):
        git(after, "worktree", "add", "--quiet", "--detach", str(before), baseline)
    for platform, pairs in plan["scenes"].items():
        if not pairs:
            continue
        label = f"{platform} screenshots"
        try:
            fixture = "src/reference/fixtures/synthetic.xml"
            if git(before, "rev-parse", f"HEAD:{fixture}") != git(after, "rev-parse", f"HEAD:{fixture}"):
                raise ValueError("The revisions use different synthetic portfolios. Record a manual comparison with matching inputs.")
            paths = [capture(source, platform, [pair[index] for pair in pairs], plan["language"],
                             workspace / f"capture-{platform}-{index}")
                     for index, source in enumerate((before, after))]
            for index, (old, new) in enumerate(pairs, 1):
                shutil.copyfile(paths[0][old], result / f"{platform}-{index}-before.png")
                shutil.copyfile(paths[1][new], result / f"{platform}-{index}-after.png")
            outcomes[label] = True
        except (ValueError, OSError, subprocess.CalledProcessError) as error:
            print(f"{label}: {error}", file=sys.stderr)
            for image in result.glob(f"{platform}-*.png"):
                image.unlink()
            outcomes[label] = False
    write_manifest(result, {"head": plan["head"], "baseline": baseline, "outcomes": outcomes})


def publish_implementation(plan, result, manifest, workspace):
    head = manifest["head"]
    initial = plan["head"]
    if not SHA.fullmatch(head):
        raise ValueError("Invalid implementation commit.")
    issue = mac_issue(plan["number"])
    ref = plan["branch"]
    pr = open_branch_pr(ref)
    remote = optional_ref(ref)
    if pr and not pr["draft"] and remote != head:
        raise ValueError("The PR is no longer a draft. Convert it back before publishing changes.")
    if remote not in (plan["remote"], head):
        raise ValueError("The feature branch moved. Start a fresh run against its current head.")
    if remote != head:
        checkout(workspace, initial)
        git(workspace, "fetch", "--quiet", str(result / "change.bundle"), "HEAD")
        if git(workspace, "rev-parse", "FETCH_HEAD") != head or git(workspace, "merge-base", initial, head) != initial:
            raise ValueError("The submitted change does not extend the selected commit.")
        git(workspace, "-c", "credential.helper=", "-c", "credential.helper=!gh auth git-credential",
            "push", GIT_URL, f"{head}:refs/heads/{ref}")
    if not pr:
        try:
            pr = open_branch_pr(ref) or api("pulls", "POST", {
                "title": issue["title"], "head": ref, "base": "main", "draft": True,
                "body": (f"Closes #{plan['number']}\n\n"
                         "## Before and after\n\nReview evidence pending.\n\n"
                         "## Verification\n\nRequest independent review with `/cockpit-review`. "
                         "Record checks and comparison evidence before requesting approval."),
            })
        except HTTPError as error:
            if error.code not in (403, 422):
                raise
            compare = f"https://github.com/{REPOSITORY}/compare/main...{quote(ref, safe='')}?expand=1"
            raise RuntimeError(f"GitHub rejected PR creation (HTTP {error.code}). The branch is available at {compare}.") from error
    print(f"Draft PR: {pr['html_url']}")


def publish_images(number, head, result, files):
    if not files:
        return None
    route = f"pulls/{number}/{head}/{os.environ['GITHUB_RUN_ID']}-{os.environ['GITHUB_RUN_ATTEMPT']}"
    tree = []
    for file in files:
        data = (result / file).read_bytes()
        if not data.startswith(b"\x89PNG\r\n\x1a\n") or len(data) > 10 * 1024 * 1024:
            raise ValueError(f"Invalid screenshot: {file}")
        blob = api("git/blobs", "POST", {"encoding": "base64", "content": base64.b64encode(data).decode()})
        tree.append({"mode": "100644", "type": "blob", "path": f"{route}/{file}", "sha": blob["sha"]})
    for attempt in range(3):
        parent = optional_ref(EVIDENCE_BRANCH)
        payload = {"tree": tree}
        if parent:
            payload["base_tree"] = api(f"git/commits/{parent}")["tree"]["sha"]
        snapshot = api("git/trees", "POST", payload)["sha"]
        commit = api("git/commits", "POST", {
            "tree": snapshot, "parents": [parent] if parent else [],
            "message": f"Record Cockpit review screenshots for #{number}",
        })["sha"]
        try:
            if parent:
                api(f"git/refs/heads/{EVIDENCE_BRANCH}", "PATCH", {"sha": commit, "force": False})
            else:
                api("git/refs", "POST", {"ref": f"refs/heads/{EVIDENCE_BRANCH}", "sha": commit})
        except HTTPError as error:
            if error.code not in (409, 422) or attempt == 2 or optional_ref(EVIDENCE_BRANCH) == parent:
                raise
            continue
        return f"https://raw.githubusercontent.com/{REPOSITORY}/{commit}/{route}"
    raise RuntimeError("The screenshot evidence branch kept changing.")


def publish_verification(plan, result, manifest):
    number = plan["number"]
    current = api(f"pulls/{number}")
    if (current["state"] != "open" or current["head"]["sha"] != plan["head"]
            or current["base"]["sha"] != plan["base"]):
        raise ValueError("The PR changed after dispatch. Start a fresh verification.")
    outcomes = manifest["outcomes"]
    expected = {f"{platform} screenshots" for platform, pairs in plan["scenes"].items() if pairs}
    if plan["checks"]:
        expected.add("Affected checks")
    if (manifest["head"] != plan["head"] or not SHA.fullmatch(manifest["baseline"])
            or outcomes.keys() != expected or any(type(value) is not bool for value in outcomes.values())):
        raise ValueError("The verification report does not match the selected PR and checks.")
    files = []
    rows = []
    for platform, pairs in plan["scenes"].items():
        if outcomes.get(f"{platform} screenshots"):
            for index, (before, after) in enumerate(pairs, 1):
                old = f"{platform}-{index}-before.png"
                new = f"{platform}-{index}-after.png"
                files.extend((old, new))
                rows.append((platform, before, after, old, new))
    url = publish_images(number, plan["head"], result, files)
    lines = ["## Cockpit factory verification", "", f"Base commit `{manifest['baseline']}`",
             f"PR commit `{plan['head']}`", ""]
    lines += [f"- {label} · {'Passed' if passed else 'Failed'}" for label, passed in outcomes.items()]
    if rows:
        lines += ["", f"Language `{plan['language']}` · synthetic portfolio", "",
                  "| Platform | Before | After |", "| --- | --- | --- |"]
        for platform, before, after, old, new in rows:
            lines.append(f"| {platform} | ![{before}]({url}/{old}) | ![{after}]({url}/{new}) |")
    api(f"issues/{number}/comments", "POST", {"body": "\n".join(lines)})
    print(f"Verification published: {current['html_url']}")
    if not all(outcomes.values()):
        raise RuntimeError("Verification failed. The details are recorded in the PR and job logs.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("operation", choices=("plan", "implement", "verify", "publish"))
    parser.add_argument("path", type=Path)
    args = parser.parse_args()
    path = args.path.resolve()
    if args.operation == "plan":
        plan(path)
        return
    selection = json.loads(os.environ["FACTORY_PLAN"])
    with tempfile.TemporaryDirectory(prefix="cockpit-factory-", dir=os.environ.get("RUNNER_TEMP")) as temporary:
        workspace = Path(temporary)
        if args.operation == "publish":
            manifest = json.loads((path / "manifest.json").read_text(encoding="utf-8"))
            if selection["operation"] == "implement":
                publish_implementation(selection, path, manifest, workspace)
            else:
                publish_verification(selection, path, manifest)
        else:
            path.mkdir()
            worker = implement if args.operation == "implement" else verify
            worker(selection, path, workspace)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, RuntimeError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
