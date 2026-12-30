# 用 MCP 连接 SlClash

手机提供 13 个工具和 4 个诊断模板。日常使用只需支持 Streamable HTTP 的本地客户端。开发者还可以在电脑上单独配置 [ADB 伴生桥](#开发者-adb-伴生桥)，读取 Android 系统证据。

## 三步局域网接入

1. 手机与电脑连接同一可信 Wi-Fi。打开「工具 → 应用与维护 → MCP 服务」，开启「启用 MCP 服务」。服务默认关闭，开启后默认仅监听本机 `127.0.0.1:17899`。
2. 设置访问密钥，打开「允许局域网访问」。手机将监听 `0.0.0.0`。复制页面显示的 Wi-Fi 地址或「复制 MCP 配置 JSON」。留空密钥时，能连接该端口的设备都可以读取数据、控制 VPN 和提交覆写。
3. 在电脑客户端添加 HTTP 服务，按下方格式替换示例地址和密钥。连接后查看工具列表，先试「用 SlClash 做一次全面体检，不发起主动探测」。使用完毕关闭手机 MCP 服务。

允许局域网访问时，即使服务已关闭，[设置页](../lib/views/mcp_settings.dart)仍可按需预览地址和复制配置。预览地址不表示端口已监听。关闭服务后，[控制器](../lib/services/agent/mcp_controller.dart)不再因网络或前后台变化自动枚举网卡。

### 客户端配置

手机复制的 JSON 使用 [Claude Code](https://code.claude.com/docs/en/mcp) 的 `http` 格式。以下示例使用密钥，连接前替换示例 IP 和 `YOUR_TOKEN`。

```json
{
  "mcpServers": {
    "slclash": {
      "type": "http",
      "url": "http://192.168.1.20:17899/mcp",
      "headers": {"Authorization": "Bearer YOUR_TOKEN"}
    }
  }
}
```

[Cursor](https://cursor.com/docs/context/mcp) 的 `mcp.json` 可使用以下带密钥的写法。

```json
{
  "mcpServers": {
    "slclash": {
      "url": "http://192.168.1.20:17899/mcp",
      "headers": {"Authorization": "Bearer YOUR_TOKEN"}
    }
  }
}
```

[Antigravity](https://antigravity.google/docs/mcp/) 可用 `serverUrl` 指定 Streamable HTTP 地址。

```json
{
  "mcpServers": {
    "slclash": {
      "serverUrl": "http://192.168.1.20:17899/mcp",
      "headers": {"Authorization": "Bearer YOUR_TOKEN"}
    }
  }
}
```

[Codex](https://developers.openai.com/codex/mcp/) 在 `~/.codex/config.toml` 中填写上述 JSON 里的地址。将环境变量 `SLCLASH_MCP_TOKEN` 设为密钥本身，免密时省略最后一行。

```toml
[mcp_servers.slclash]
url = "http://192.168.1.20:17899/mcp"
bearer_token_env_var = "SLCLASH_MCP_TOKEN"
```

Token 非空时必须发送 `Authorization: Bearer <token>`，缺失或不匹配返回 401。免密 JSON 省略整个 `headers`。HTTP 明文传输，避免在公共网络暴露端口，含密钥的配置不要提交到仓库。

**局域网免密访问仅在本次应用运行期间有效。** 应用冷启动时会关闭该服务并保存关闭状态，保留局域网选项和端口，需要时手动重新开启。仅本机监听或已设置密钥时，仍按已保存的开关自动恢复。免密局域网仍可远程操控代理、修改配置和查看日志，但会拒绝 `includeSecrets: true`。需要明文密钥时请先设置访问密钥，或关闭局域网访问并使用本机或 ADB 转发。

服务接受 `POST /mcp` 并返回 JSON，不提供 SSE 长连接。带 `Origin` 的请求会收到 403，浏览器直接打开地址无法验证握手。单次请求体上限为 256 KiB。连接失败时核对应用进程、服务状态、Wi-Fi IP、端口和路由器的客户端隔离设置。

## 手机工具速查

| 工具 | 类型 | 用法 |
| --- | --- | --- |
| `run_full_checkup` | 只读 | 汇总 VPN 回执、配置、体检、智能暂停和运行状态。显式传 `probeNetwork: true` 才进行网络探测。 |
| `get_health_checkup` | 只读 | 读取运行体检的覆盖情况、分项和解读规则。 |
| `get_effective_config` | 只读 | 按 `section` 查看生效配置、来源、约束及规则顺序。 |
| `get_connections` | 只读 | 按目标、规则或进程过滤活跃连接。 |
| `get_logs` | 只读 | 按关键词和最低级别查内核日志，最新在前。服务运行时最多缓存 500 条，与手机日志页共享日志流。 |
| `get_providers_and_resources` | 只读 | 查看 Provider、规则和 Geo 资源的更新及退避状态。 |
| `get_proxies` | 只读 | 查运行时策略组、叶子节点、延迟与媒体检测缓存。 |
| `trace_target` | 只读 | 追踪域名、URL、IP 或包名。对公网目标显式传 `activeProbe: true` 可发起请求，尝试获取实测规则与代理链。 |
| `control_runtime` | 热操控 | 启停 VPN、智能暂停或恢复、切换模式、设置日志级别、关闭或重置连接。 |
| `select_or_benchmark_proxy` | 热操控 | 选组内成员，或测试最多 30 个候选。自动优选需指定 `group` 和 `autoSelectBest: true`。 |
| `probe_media_node` | 热操控 | 对 1–5 个指定节点单独执行 `health`、`gpt` 或 `youtube` 检测。 |
| `preview_config_override` | 只读预检 | 生成最小覆写的折叠 Diff、影响等级和一次性提案。 |
| `apply_config_override` | 覆写提交 | 用 `proposalId` 确认提交，或用 `rollbackLast: true` 撤销上一次成功提交。 |

### 如何解读回执

- `run_full_checkup` 的体检状态为 `ok` 时附带 `interpretationRules`。某一项不可用时先看 `reason`，区分内核未就绪、没有当前订阅、服务不可用或读取失败。
- `trace_target` 的 `staticMatchNote` 提醒静态结果只检查直接规则和 MATCH 兜底，不展开 RULE-SET、GEOSITE、GEOIP。以主动探测、实时连接或日志确认实际命中。
- 测速的 `totalEligible` 表示符合条件的节点总数，`testedCount` 表示实际测试数。若 `truncated: true`，最快节点仅代表本次测试范围。
- `control_runtime` 的 `set_mode` 持久化全局设置（`mode` 属方案 B 全局白名单），沿用仪表盘行为并清除当前订阅冲突的模式覆写；`set_log_level` 按方案 B 持久化到当前订阅作用域（`scope: "profile"`）并清理历史全局 `log-level` 覆写。查看 `previousValue`、`previousSource`、`afterValue` 和 `phase`；旧值或来源不可读时可能为空，`pending` 和 `applying` 表示仍在处理。
- 临时调整日志后，传 `{"action":"set_log_level","logLevel":"default"}` 可清除当前订阅的日志级别覆写（并清理遗留全局覆写），核对 `clearedOverride: true`。若要恢复原值，请明确设置目标级别。

### 四个诊断模板

- `slclash_diagnose_issue` 根据症状和目标检查会话、分流与连接。
- `slclash_review_health_report` 按采样范围解读体检，区分配置建议和应用故障线索。
- `slclash_pick_best_node` 依据指定策略组、延迟或服务需求选线。
- `slclash_craft_override` 引导先取证、再预检，展示差异并征得确认后提交。

### 覆写与撤销

先调用 `preview_config_override`，例如传入 `{"scope":"profile","setFields":{"log-level":"debug"}}`。默认仅作用于当前订阅，`global` 仅支持方案 B 白名单字段（`globalOverrideWhitelist`：`mode`、`mixed-port`、`allow-lan`、`external-controller`），`yamlPatch` 仅限订阅作用域。脚本型订阅请在手机本地预览。

核对 `valid`、`diff`、`warnings` 与 `applyKind`（无影响、热更新、重载或重连 VPN）。`coreValidated` 仅表示是否执行过内核校验，校验结果看 `valid`。内核未就绪时跳过校验并返回 `coreValidated: false`。

确认后调用 `apply_config_override`，传入 `{"proposalId":"预检返回的 ID"}`。提案 5 分钟过期，最多缓存 16 个。提案与撤销快照绑定订阅原文的 SHA-256，即使 URL 相同，后台刷新改变原文也会导致旧快照失效。遇到 `stale_proposal` 请重新读取配置并预检。

以实际回执为准。`applied` 表示已生效，`deferred` 表示等待生效，失败时核对回滚结果。需要撤销时单独传 `{"rollbackLast":true}`。后续编辑可能使撤销失效，停止服务会清除内存提案和撤销快照。

提交后等待确认超过 12 秒时，返回 `phase: "timeout"`、`confirmed: false`、`unconfirmed: true` 和 `mayStillApply: true`。改动仍可能稍后生效，请先用 `run_full_checkup` 核对队列状态和实际配置，不要盲目重试。

## 隐私与运行体检

运行体检使用当前 V5 账本。工具直接复用 [DiagnosticReport](../lib/services/diagnostics/report.dart)，响应中的 `version` 是应用版本。构建支持但本次读取失败时，`available: true`、`enabled: null`、`status: "unavailable"`，不能据此判定用户关闭了记录。

- 排障默认可见域名、IP、包名、规则、代理链、DNS、嗅探配置、智能暂停轨迹和日志。日志可能含敏感数据。热操控可直接执行，只向可信客户端开放权限。
- 配置与 Diff 默认隐藏认证密码、`secret`、节点密码、UUID、私钥、PSK、Token、混淆密码及 Provider URL 中可识别的凭据参数。仅在确有需要时向支持的工具传 `includeSecrets: true`（全面体检、生效配置、覆写预检）。
- MCP 禁止改写 `authentication`、`secret`、`auth-key` 和订阅原文。持久化配置覆写通过 `ConfigOverrides` 与 `SettingsApplyQueue` 提交。MCP 开关、地址相关选项、端口和密钥仅存本机，不进入统一备份。
- Beta 和常规 Profile 可在「工具 → 日志 → 更多 → 运行体检」打开本地记录。查询 `hours` 可选 24 或 168。先看 `coverage` 与 `interpretationRules`，缺样本不能判定正常，阶段计数不能相加当作故障次数。
- 本地记录关闭时返回 `disabled`。正式版不支持运行体检，返回 `available: false` 和 `status: "unavailable"`，其余 MCP 工具仍可用。详见[体检口径](beta-diagnostics.md)。

## 开发约束

- [服务入口](../lib/services/agent/agent_service.dart)串行启停。工具名必须唯一，登记参数、只读及副作用标记、超时和错误行为。服务使用 JSON 响应，限制请求体 256 KiB。配置密钥后必须精确校验 Bearer，失败返回 401。局域网免密仅限本次启用，冷启动复位；免密局域网不得导出凭据。
- 日志页和 MCP 各持独立租约，最后一个持有者退出才停止收集。保留 500 条内存窗口。查询连接、日志或体检不自动触发批量媒体探测。
- 覆写从同一份订阅快照合成、预检并展示差异，提交前再次比对原文和来源。底层配置校验与应用队列复用应用路径，禁止通过 external-controller 旁路写入。撤销也要复核基底。只读错误和未确认写入应分别处理。
- [协议测试](../test/services/agent/mcp_http_server_test.dart)和[语义测试](../test/services/agent/agent_semantics_test.dart)分别验证连接和事务，伴生桥测试不能替代手机端协议验证。

## 开发者 ADB 伴生桥

电脑需 Python 3.8+ 和 Android Platform Tools，手机已授权 ADB 调试。无需安装 Python 依赖。在仓库根目录运行 `python tool/slclash_adb_mcp.py --self-check`，核对设备、已安装包、主进程 PID 和现有转发。单台在线时自动选择，多台时加 `--serial 设备序列号`，可用 `--adb` 指定可执行文件。

将桥注册成独立的 stdio 服务，替换为本机绝对路径。启动参数中不要放 `--self-check`。

```json
{
  "mcpServers": {
    "slclash-adb": {
      "command": "python",
      "args": ["/path/to/SlClash/tool/slclash_adb_mcp.py"]
    }
  }
}
```

1. 用 `adb_device_status` 核对设备和转发。若需要唤醒 Profile，调用 `adb_manage_bridge` 并传 `{"action":"wake_app"}`。手机端仍需开启 MCP，可保持局域网访问关闭。
2. 确认本机端口空闲后，传 `{"action":"forward","localPort":17899,"remotePort":17899}`，等价于 `adb forward tcp:17899 tcp:17899`。将手机 HTTP 服务地址改为 `http://127.0.0.1:17899/mcp`，沿用手机密钥设置。
3. 用 `adb_logcat` 传 `{"package":"com.slclash.app.profile","tag":"Phase4Mark","minLevel":"I","lines":80}`，对照 `get_logs` 的内核记录。也可按 `flutter`、`AndroidRuntime` 标签或 `query` 关键词过滤。省略包名会读取其他进程的日志，分享前请检查内容。
4. 用 `adb_dumpsys_network` 对照 `run_full_checkup` 的 VPN 回执，检查接口、链路地址、DNS、路由和内存。传 `includeMeminfo: false` 可跳过内存查询。系统网络摘要覆盖整台设备。
5. 用完传 `{"action":"remove_forward","localPort":17899}` 移除转发，按需关闭手机服务。

包参数仅允许 `com.slclash.app`、`com.slclash.app.profile`、`com.slclash.app.dev`。唤醒和内存查询默认选 Profile。端口范围为 1024–65535。每次 ADB 命令限时 10 秒，保留输出和单次响应上限均为 64 KiB。日志在最近 500 行的有界切片内过滤，`totalMatched` 指切片内匹配数，默认返回最后 150 行，可选 1–500 行。遇到 `truncated: true` 时请留意证据不完整。
