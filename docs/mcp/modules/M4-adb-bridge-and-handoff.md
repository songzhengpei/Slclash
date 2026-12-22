# 模块工单 · M4：开发者可选 ADB 伴生桥、文档收口与全量回归

> **开工前必读**：[开发宪章](../CHARTER.md) · [M3 工单](M3-trace-and-override-commit.md) · [开发与发布](../../development.md) · [AGENTS.md](../../../AGENTS.md)
> **工作分支**：继续在 `feat/mcp`（基于 M3 复验通过提交 `f0ff2201`）施工。
> **里程碑目标**：完成 **开发者可选桌面 ADB 伴生 MCP 桥**、**用户与开发者文档收口**、以及 **全量三端回归验证**，让 `feat/mcp` 达到随时可合入 `beta` 的发布就绪状态。
> **范围边界**：本模块**不修改任何手机 App 运行代码（`lib/`、`android/`、`core/` 均为 0 改动）**，只交付 `tool/`、`docs/` 与对应单元测试。完成后立即停步等待最终主审放行与合入决策。

---

## 1. 交付目标（3 项收口任务）

### 任务 1：零依赖开发者桌面 ADB 伴生 MCP 桥（`tool/slclash_adb_mcp.py`）
- 新建 `tool/slclash_adb_mcp.py`（≤ 450 行，**仅使用 Python 3 标准库**，零 `pip` 依赖）：
  - 实现标准 MCP **stdio** JSON-RPC 2.0 服务端（按行读取/输出 JSON-RPC，兼容 `initialize` [`2025-03-26` / `2024-11-05`]、`notifications/initialized`、`ping`、`tools/list`、`tools/call`）。
  - 支持命令行参数：
    - `--serial <device_serial>`（可选指定 ADB 设备序列号，未传且仅有 1 台在线设备时自动选用，多台设备未指定时返回清晰错误列出设备）；
    - `--adb <path>`（可选指定 `adb` 路径，默认 `adb`）；
    - `--self-check`（打印设备连接、已安装 SlClash 包与转发状态的 JSON 并退出，便于快速自检）。
  - 注册 **4 个开发者系统级工具**（带标准 MCP `annotations`）：
    1. **`adb_device_status`**（`readOnlyHint: true`, `destructiveHint: false`）
       - 返回：在线设备列表、目标设备型号/Android 版本、白名单包（`com.slclash.app`、`com.slclash.app.profile`、`com.slclash.app.dev`）的安装版本与主进程/`:remote` PID 存活状态、当前 `adb forward --list` 条目。
    2. **`adb_logcat`**（`readOnlyHint: true`, `destructiveHint: false`）
       - 参数：`package`（可选白名单包名，默认不限或按该包主/`:remote` PID 过滤）、`tag`（可选标签如 `Phase4Mark`/`flutter`/`AndroidRuntime`）、`query`（可选大小写不敏感关键词）、`minLevel`（可选 `V`/`D`/`I`/`W`/`E`/`F`）、`lines`（整数 `1–500`，默认 `150`）。
       - 调用 `adb logcat -d -v threadtime` 获取有界日志切片，返回过滤后的行列表、`totalMatched`、`truncated`。
    3. **`adb_dumpsys_network`**（`readOnlyHint: true`, `destructiveHint: false`）
       - 参数：`package`（可选白名单包名，默认 `com.slclash.app.profile`）、`includeMeminfo`（布尔，默认 `true`）。
       - 从 `adb shell dumpsys connectivity` 精简提取 VPN/活跃网络摘要（接口名、链路地址、DNS、路由/TUN 概要，总输出严格截断 ≤ 64 KiB），可选附带 `adb shell dumpsys meminfo <package>` 的 TOTAL PSS/RSS 摘要行，供 AI 对照 SlClash 内部 `VpnReceipt` 与 Android 系统真相。
    4. **`adb_manage_bridge`**（`readOnlyHint: false`, `destructiveHint: false`）
       - 参数：`action`（必填枚举：`forward`、`remove_forward`、`wake_app`）、`localPort`（整数 `1024–65535`，默认 `17899`）、`remotePort`（整数 `1024–65535`，默认 `17899`）、`package`（白名单包名，默认 `com.slclash.app.profile`）。
       - `forward`：执行 `adb forward tcp:<localPort> tcp:<remotePort>` 并返回本机直连地址 `http://127.0.0.1:<localPort>/mcp`；
       - `remove_forward`：执行 `adb forward --remove tcp:<localPort>`；
       - `wake_app`：通过 `adb shell monkey -p <package> -c android.intent.category.LAUNCHER 1`（或明确启动 `MainActivity`）唤醒主进程。
  - **强安全约束**：
    - 所有 `subprocess.run` 必须 `shell=False`、严格传 `list[str]` 参数，禁止任何 shell 拼接；
    - `package` 严格白名单校验：`{'com.slclash.app', 'com.slclash.app.profile', 'com.slclash.app.dev'}`；
    - `port` 严格 `1024–65535`、`lines` 严格 `1–500`、`serial` 拒绝空白与控制字符；
    - 单次 `adb` 子进程超时上限 **10 秒**，输出硬上限 **64 KiB**。
- 新建 `tool/test_slclash_adb_mcp.py`（纯 `unittest`，mock subprocess）：
  - 覆盖 stdio MCP 握手与 `tools/list` / `tools/call`、4 个工具正常路径、白名单包拒绝非法包名、端口/行数越界拒绝、多设备未指定报错、超时与输出截断、`--self-check`。

### 任务 2：正式文档收口
- 新建 `docs/mcp.md`（≤ 180 行，面向用户与开发者，只写现行真实能力与约束，严禁虚构）：
  1. **快速接入（普通用户）**：3 步局域网直连（含 Codex / Antigravity / Claude / Cursor 的 Streamable HTTP JSON 示例，区分留空免密与 Bearer Token）；
  2. **完整能力速查**：13 个手机端工具 + 4 个诊断模板列表（标注只读 / 热操控 / 覆写提交与 `rollbackLast` 一键撤销）；
  3. **隐私脱敏与安全边界**：说明默认可见范围（排障优先）、默认脱敏项与 `includeSecrets: true` 开关、禁止修改 `authentication`/`secret` 与订阅原文、设备本地存储不进统一备份；
  4. **运行体检 V4 联动说明**：说明 Beta/Profile 完整支持与正式版优雅降级；
  5. **开发者 ADB 伴生桥**：`tool/slclash_adb_mcp.py` 的 stdio MCP 配置示例与 `adb forward` / `logcat` / `dumpsys` 排障组合用法。
- 更新 [docs/README.md](../../README.md)：补 1 行指向 `docs/mcp.md`。
- 更新 [docs/architecture.md](../../architecture.md)：末尾新增简洁小节「MCP 控制面」（≤ 6 行），记录现行约束（Streamable HTTP `/mcp`、复用 `ConfigOverrides`/`SettingsApplyQueue` 单写者、日志租约共享、设备本地配置隔离、0 新增 Mihomo 补丁）。
- 将 `docs/mcp/CHARTER.md` 及 `docs/mcp/modules/M1`–`M4` 规范文档一并纳入提交留档（与 `docs/tools-v2/` 保持一致）。

### 任务 3：全量三端回归验证与实机 `--self-check`
- 按下面命令全量跑通（如有真机连着 ADB，同时实跑一次 `python tool/slclash_adb_mcp.py --self-check` 验证真实设备读取正常；不修改任何 App 业务代码，无需重打 APK）。

---

## 2. 禁止区（严禁触碰）

- ❌ 严禁修改 `lib/`、`android/`、`core/`、`core/patches/mihomo/` 中的任何文件（M4 为零 App 代码改动收口轮）。
- ❌ 严禁引入第三方 Python 包依赖（仅 Python 3 标准库）。
- ❌ 严禁使用 `shell=True` 执行 ADB 命令。

---

## 3. 交卷前必跑命令（全部绿色方可提交）

```powershell
git diff --stat 703c35a8..HEAD -- core/
git diff --stat f0ff2201..HEAD -- lib/ android/ core/
python -m unittest discover -s tool -p "test_slclash_adb_mcp.py" -v
flutter analyze --no-fatal-infos lib test
flutter test
Set-Location -LiteralPath "android"; .\gradlew.bat :service:testDebugUnitTest :common:testDebugUnitTest
go -C core test ./configfixture ./providerbridge
```
（前两条 `git diff --stat` 均必须为空；若本机连着 ADB，顺手跑一条 `python tool/slclash_adb_mcp.py --self-check` 确认输出合法 JSON。）

---

## 4. 交卷与停机规则

完成后提交到 `feat/mcp` 并 `git push`，回复一份 **≤ 20 行** 的简洁交付摘要（含：提交 SHA、新增/修改文件及行数、每条回归命令实跑结果、`--self-check` 结果），然后**立即停步**，等待主审 Neon 最终排雷与 Owner 拍板合入 `beta`。
