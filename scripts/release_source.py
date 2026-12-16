"""Pin a release to one main commit, including an optional changelog commit."""
import argparse
import json
import os
import re
import subprocess


def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def release_version(tag):
    require(re.fullmatch(r"v?[0-9]+\.[0-9]+\.[0-9]+", tag), "Invalid release tag")
    version = tag.removeprefix("v")
    require(version != "9.9.9", "Reserved beta version")
    require(all(int(part) <= 2147483647 for part in version.split(".")),
            "Version component exceeds Android Int range")
    return version


def check(tag, candidate, expected_tag=None):
    """Compare main and the peeled tag from a single remote advertisement."""
    release_version(tag)
    require(git("rev-parse", "HEAD") == candidate, "HEAD differs from candidate")
    main = "refs/heads/main"
    ref = f"refs/tags/{tag}"
    rows = git("ls-remote", "origin", main, ref, ref + "^{}").splitlines()
    refs = {name: oid for oid, name in (row.split() for row in rows)}
    require(refs.get(main) == candidate, "Release candidate is not current main")
    oid = refs.get(ref, "missing")
    if expected_tag is not None:
        require(oid == expected_tag, "Remote tag changed during release")
    if oid != "missing":
        require(refs.get(ref + "^{}", oid) == candidate, "Tag targets another commit")
    return oid


def start(tag, event, ref, sha):
    if event == "workflow_dispatch":
        require(ref == "refs/heads/main", "Dispatch must run from main")
    else:
        require(event == "push" and ref == f"refs/tags/{tag}", "Unexpected release event")
    oid = check(tag, sha)
    if event == "push":
        require(oid != "missing", "Pushed tag no longer exists")
    return oid


def ensure_tag(tag, candidate, expected_tag):
    oid = check(tag, candidate, expected_tag)
    if oid == "missing":
        ref = f"refs/tags/{tag}"
        git("tag", "-a", tag, "-m", f"SlClash {tag}", candidate)
        oid = git("rev-parse", ref)
        git("push", "origin", f"{ref}:{ref}")
        check(tag, candidate, oid)
    return oid


def require_unpublished(tag):
    # A failed tag lookup could mean missing credentials, a private repository,
    # or an API outage. Require a successful listing, including draft releases.
    response = subprocess.check_output([
        "gh", "api", "--paginate", "--slurp", "repos/{owner}/{repo}/releases?per_page=100",
    ], text=True)
    pages = json.loads(response)
    require(isinstance(pages, list) and pages, "Missing release listing")
    for page in pages:
        require(isinstance(page, list), "Unexpected release listing")
        for release in page:
            require(isinstance(release, dict) and isinstance(release.get("tag_name"), str),
                    "Missing release tag")
            require(release["tag_name"] != tag, f"Release {tag} already exists")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("step", choices=("start", "freeze", "tag", "verify"))
    args = parser.parse_args()
    env = os.environ
    tag = env["RELEASE_TAG"]
    release_version(tag)
    if args.step == "start":
        oid = start(tag, env["GITHUB_EVENT_NAME"], env["GITHUB_REF"], env["GITHUB_SHA"])
    elif args.step == "freeze":
        candidate = git("rev-parse", "HEAD")
        oid = check(tag, candidate, env["TAG_OBJECT"])
        print(f"commit={candidate}")
    elif args.step == "tag":
        require_unpublished(tag)
        oid = ensure_tag(tag, env["CANDIDATE"], env["TAG_OBJECT"])
    else:
        require_unpublished(tag)
        oid = check(tag, env["CANDIDATE"], env["TAG_OBJECT"])
        require(oid != "missing", "Release tag missing")
    print(f"tag_object={oid}")


if __name__ == "__main__":
    main()
