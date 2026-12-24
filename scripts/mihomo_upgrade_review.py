"""Read an official commit range and preflight patches before any SDK setup."""
import argparse
import os
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CORE = ROOT / "core/Clash.Meta"
PATCHES = ROOT / "core/patches/mihomo"
TAG = re.compile(r'\b(yaml|proxy|json|group|provider|inbound):"([^",]+)')
SECRET = re.compile(r"secret|pass(word|wd)?|userkey|(?:private|primary|protection)-key|tls-crypt|auth|credential|token|psk|^(?:seed|key)$", re.I)
REMOVAL = re.compile(r"\bbreak(?:ing)?\b|deprecat|rename|remove|drop support|incompatib", re.I)
FEATURE = re.compile(r"\bfeat\b|support|default|enable|disable", re.I)


def git(*args):
    return subprocess.check_output(["git", "-C", CORE, *args], encoding="utf-8",
                                   errors="replace")


def fields(source):
    """Scope tags to the Go struct so moves between options remain visible."""
    owner = ""
    result = set()
    for line in source.splitlines():
        match = re.match(r"^type (\w+) struct\s*{", line)
        if match:
            owner = match[1]
        if line.startswith("}"):
            owner = ""
        if owner and not line.lstrip().startswith("//"):
            for kind, key in TAG.findall(line):
                if key != "-":
                    result.add((owner, kind, key))
    return result


def patch_preflight(target, paths):
    # An isolated index permits ordered, cumulative checks with no changes to
    # the build checkout. Later failures can be consequences of an earlier one.
    from check_repo_health import PATCHES as inventory
    rows = []
    failures = []
    with tempfile.TemporaryDirectory() as tmp:
        env = os.environ | {"GIT_INDEX_FILE": str(Path(tmp) / "check.index")}
        git_cmd = ["git", "-C", CORE]
        subprocess.run([*git_cmd, "read-tree", target], check=True, env=env)
        for name in inventory:
            patch = PATCHES / name
            touched = set(re.findall(r"^diff --git a/(.*?) b/", patch.read_text("utf-8"), re.M))
            overlap = sorted(paths & touched)
            run = subprocess.run([*git_cmd, "apply", "--cached", "--whitespace=nowarn",
                                  patch], env=env, text=True, encoding="utf-8",
                                 errors="replace", capture_output=True)
            if run.returncode:
                failures.append(name)
                status = "冲突或前置补丁缺失 · " + " / ".join(run.stderr.splitlines()[:3])
            else:
                status = "文本匹配"
            if overlap:
                status += " · 复核能否退役或缩减，涉及 " + "、".join(overlap)
            rows.append(f"{name} · {status}")
    return rows, failures


def code(value):
    return "\x60" + value.replace("\x60", "'").replace("@", "＠").replace("\n", " ") + "\x60"


def review(base, target, tag, beta, notes):
    changed = git("diff", "--no-renames", "--name-status", base, target).splitlines()
    paths = {line.split("\t", 1)[1] for line in changed}
    commits = git("log", "--format=%h %s", f"{base}..{target}").splitlines()
    added, removed, api = [], [], []
    for line in changed:
        status, path = line.split("\t", 1)
        if not path.endswith(".go") or path.endswith("_test.go"):
            continue
        old = fields(git("show", f"{base}:{path}")) if status != "A" else set()
        new = fields(git("show", f"{target}:{path}")) if status != "D" else set()
        for changes, dest in [(new - old, added), (old - new, removed)]:
            dest.extend(f"{path} · {owner} · {kind} {key}"
                        for owner, kind, key in sorted(changes))
    diff = git("diff", "-U0", base, target, "--", "*.go", ":!*_test.go")
    for line in diff.splitlines():
        if re.match(r"^[+-]func (?:\([^)]*\) )?[A-Z]", line):
            api.append(line[:230])
    patches, conflicts = patch_preflight(target, paths)
    secrets = [line for line in added if SECRET.search(line.split()[-1])]
    signals = [line for line in commits if REMOVAL.search(line)]
    features = [line for line in commits if FEATURE.search(line)]
    android = sorted(p for p in paths if re.search(r"android|tun/|dns/|dialer/|tunnel/|go\.mod", p))
    high = conflicts or removed or signals or secrets
    risk = "高" if high else "中" if added or features or android or api else "低"
    if conflicts:
        conclusion = "补丁冲突，需优先评估退役或缩减"
    elif high:
        conclusion = "需复核兼容性和敏感字段"
    elif added or features:
        conclusion = "建议评估产品和界面后合并"
    else:
        conclusion = "需核对自动验证结果与实际运行行为"
    url = "https://github.com/MetaCubeX/mihomo"
    lines = [
        "## 上游变更与产品评估", "",
        f"基于 beta {code(beta)}，目标 [{tag}]({url}/releases/tag/{tag})。"
        f"[完整差异]({url}/compare/{base}...{target}) 共 {len(commits)} 个提交，{len(paths)} 个文件。",
        f"风险初筛为{risk}。{conclusion}。本节不代表编译、行为测试或实机验证通过。",
        "", "字段按 Go 结构体和标签静态比对。移动、改名和 JSON 别名也会产生候选项。"
        "请核对默认值、配置透传和 Android 实际消费路径，再决定新增、调整、移除入口或仅保留 YAML。",
        "优先复测官方原版。仅为可复现缺口保留补丁，文本匹配不能证明行为兼容。",
    ]

    def section(title, items, limit=5000):
        lines.extend(["", "### " + title, ""])
        if not items:
            lines.append("未识别到候选项，仍需人工核对。")
        for i, item in enumerate(items):
            if len(item) > limit:
                lines.append(f"另有 {len(items) - i} 项或长文本，见完整差异。")
                break
            lines.append("- " + code(item))
            limit -= len(item) + 6

    section("补丁冲突与退出评估", patches, 9000)
    section("敏感字段与默认脱敏", secrets)
    section("代理组、Provider 与入站字段", [
        field for field in added if field.split(" · ")[-1].startswith(("group ", "provider ", "inbound "))
    ], 2300)
    section("UI 提醒 · 新增字段", added)
    section("UI 提醒 · 删除、改名与不兼容信号", removed + signals)
    section("功能和默认值变化", features)
    section("Android、DNS、TUN 与依赖回归", android, 3000)
    section("导出接口变化", api)
    section("发布说明摘录", [s for s in notes.splitlines() if s.strip()], 3500)
    section("上游提交", commits, 6000)
    return "\n".join(lines) + "\n", conclusion, risk, conflicts


def main():
    parser = argparse.ArgumentParser()
    for key in ("base", "target", "tag", "beta", "output"):
        parser.add_argument("--" + key, required=True)
    parser.add_argument("--notes", type=Path)
    args = parser.parse_args()
    if not re.fullmatch(r"v\d+\.\d+\.\d+", args.tag):
        parser.error("expected an official stable tag")
    for sha in (args.base, args.target, args.beta):
        if not re.fullmatch("[0-9a-f]{40}", sha):
            parser.error("expected a full commit SHA")
    notes = args.notes.read_text("utf-8") if args.notes else ""
    body, conclusion, risk, conflicts = review(args.base, args.target, args.tag, args.beta, notes)
    Path(args.output).write_text(body, encoding="utf-8")
    if "GITHUB_STEP_SUMMARY" in os.environ:
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as summary:
            summary.write(body)
    if "GITHUB_OUTPUT" in os.environ:
        with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
            print(f"patch_conflicts={len(conflicts)}", file=output)
            print(f"conclusion={conclusion}\nrisk={risk}\nreport_file={args.output}", file=output)
    if conflicts:
        print("Patch conflicts: " + ", ".join(conflicts))


if __name__ == "__main__":
    main()
