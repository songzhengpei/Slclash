# 7360 · 端口选择、客户端认证和订阅更新

[构建源码 6795a3ab](https://github.com/songzhengpei/Slclash/commit/6795a3aba4fe3a2b12a65e18a0cb8fd756a4a2ef) · [逐项状态](tasks.csv) · [独立复核](independent.md) · [逐协议清单](branches.tsv)

**升级提示。** 如果在旧体验包为 Hysteria2、Mieru 或 TUIC 保存过密码等敏感覆写，升级后可能看到冲突。旧记录缺少核实连接目标所需的信息。先核对当前订阅里的目标和认证方式，再决定重新填写或恢复跟随。原订阅不改写，冲突记录保留。未发现用户手机真实泄露的证据。

## 表单前后对照

每张图左侧为 7359，右侧为 7360。图片来自 Flutter 挂载实际页面，使用合成地址和测试凭据。深色宽 320 dp、字号 1.3 倍，浅色宽 384 dp。点开看原图。

|页面|浅色|深色|
|---|---|---|
|Hysteria2 出站|[连接端口与跳跃间隔](screens/datagram/hysteria2-proxies-384.png)|[窄屏域名](screens/datagram/hysteria2-proxies-320.png)|
|Mieru 出站|[端口二选一](screens/datagram/mieru-proxies-384.png)|[传输协议](screens/datagram/mieru-proxies-320.png)|
|TUIC 出站|[v4 与 v5 认证](screens/datagram/tuic-proxies-384.png)|[密码遮罩](screens/datagram/tuic-proxies-320.png)|
|TUIC 监听|[允许两类客户端](screens/datagram/tuic-listeners-384.png)|[空认证说明](screens/datagram/tuic-listeners-320.png)|

![Hysteria2 改前在其他设置中分散端口，改后紧跟必填项成组显示](screens/datagram/hysteria2-proxies-384.png)

![TUIC 监听改前只有英文键名，改后显示两类认证和空配置的实际后果](screens/datagram/tuic-listeners-320.png)

## 使用体验

|以前的情况|现在的处理|
|---|---|
|端口和认证字段跟着配置的键顺序散落在其他设置里。|先看必填项，再看连接端口或身份验证。收起当前分支用不到的新增建议。保留原文中已存在的其他字段。|
|Hysteria2 填了跳跃端口后，单端口写 0 也会报错。切换混淆可能带入另一模式的密码。|单端口和跳跃端口可同时填，也可只填跳跃端口。支持斜杠和逗号分隔。混淆可选无、Salamander、Gecko，各自保留临时内容。切回恢复，取消不写入。已有兼容拼写可能混用时，提示在 YAML 一起修改。|
|Mieru 单端口、范围和传输条件不够明确，监听端口缺失也能完成表单。|出站单端口和范围二选一，保留冲突输入供修改。握手和复用改为选项。监听必须填端口，TCP 空闲超时为 0 或至少 60 秒。|
|TUIC 出站与监听认证方式难区分，格式错误的 UUID 可能被内核转成全零，重复用户会互相覆盖。|出站表单选 v4 令牌或 v5 UUID 加密码。监听可同时配置两种，均未配置时说明端口绑定后仍无法认证。拒绝空令牌条目、无效或归一后重复的用户标识。试算按内核实际优先级核对已展开的 YAML，已有两种认证的出站以非空令牌为先。|
|禁用 SNI 后，单看“跳过证书验证”开关可能误以为默认验证仍有效。|TUIC 显示同时跳过默认验证的风险。按内核匹配兼容拼写，歧义不猜测。不同协议的拥塞控制默认值、超时单位和适用条件分开说明。|

Hysteria2 的 Gecko 包长以 512 和 1200 字节解释零值，检查上下限与 2048 字节上界。启用 Realm 时核对控制服务地址，出站与跳跃端口互斥，监听还需 Realm ID 和 STUN 服务器。真实 Realm 协商、NAT 穿透及多端口定时迁移仍待验证。

## 订阅更新的两个方向

之前只核对基础主机、端口和监听地址，无法识别同名节点换了跳跃端口、实际 IP 或账号。合成测试重现两类问题。一个是把用户保存的密码带到新的目标，另一个是把旧的目标设置用到订阅刚更新的凭据上。

- [1d5c2d02](https://github.com/songzhengpei/Slclash/commit/1d5c2d02) 增加按协议计算的身份摘要。Hysteria2 核对跳跃端口、混淆、Realm，Mieru 核对端口范围、用户名和传输，TUIC 核对实际 IP、认证分支和禁用 SNI。两个 TLS 协议还核对服务器名、证书校验策略与指纹。摘要不写入未编辑的原始凭据。
- 只改上游 UDP 等无关选项，原目标上的单独密码覆写可以继续生效。切换连接目标或认证分支时更保守，需要核对整个原节点。这种情况下即使同时有看似无关的更新，也可能需要重新确认。
- 覆盖当前订阅、授权给指定订阅的全局修改和公共值叠加。名称歧义、旧记录缺少依据时暂停有关修改并显示冲突。仍须单独核实动态下载的提供方和未覆盖协议。

## 复验入口

- [表单操作](../../../test/views/runtime_datagram_flow_test.dart)覆盖取消、恢复跟随、切回混淆、移除再添加跳跃端口、认证切换。另有[分支模型](../../../test/views/runtime_datagram_validation_test.dart)、[搜索与隐私](../../../test/views/runtime_datagram_spec_test.dart)、[离线试算](../../../test/mihomo/runtime_preflight_test.dart)、[具名重放](../../../test/mihomo/runtime_datagram_replay_test.dart)和[全局试算](../../../test/mihomo/runtime_trial_test.dart)。
- [内核回环测试](../../../core/runtime_datagram_test.go)使用本机临时监听器、内存测试证书和 HTTP 服务。分别通过 TUIC v4、v5，Hysteria2 Gecko、Salamander，Mieru TCP、UDP 传输发出 HTTP 请求，核对 204 状态码和指定响应头。Mieru 的 UDP 描述代理传输，目标请求仍为 TCP。域名只用于证书校验，测试目标为回环地址。
- 试算不主动下载远程内容，不运行真实代理协商。上述连接只由独立的内核测试发起。尚未验证手机的 VPN 授权、系统代理、后台恢复、实际外网或持续多日的运行结果。体验包不触发正式版或 Beta 发布。
- [f81deb53 的验证补充](https://github.com/songzhengpei/Slclash/commit/f81deb53)在同一监听端口核对 TLS。对 TUIC 和 Hysteria2 的四种组合，手动加入测试根证书后拿到目标响应，撤销后要求明确的 `x509.UnknownAuthorityError`，恢复后重新取得响应。单纯超时不能通过。逐次核对监听回执为已启动，并排除样本用户名标识、令牌、密码、私钥和节点名。六条链路的扩展测试各重复五次通过。该提交只改测试文件。

## 构建和回退

[安装包和摘要](README.md)对应 6795a3ab。后续 2d8aed4c 与 f81deb53 只扩充清单、工具和测试。应用代码与 APK 来源相同。后续复核未发现新增的本轮阻断，剩余歧义提示问题见[独立复核](independent.md)。

|验证层|结果和限制|
|---|---|
|Flutter|全仓 2,685 项通过，3 项既有跳过。控件分类工具修改后再跑矩阵与清单，13 项通过。全仓分析 0 错误、0 警告、95 条提示。|
|既有跳过|[回归脚本](../../../test/mihomo/runtime_config_regression_test.dart)中的脚本常见值改写需要宿主机 QuickJS。未知顶层字段、DNS 与 TUN 未知同级字段这两项在 Mihomo 的强类型归一化中会丢失。原始订阅和编辑草稿保留未知内容，不把它们计入内核已采用项。|
|Go 与补丁|固定副本复跑补丁和契约检查。构建工具 10 项、Python 9 项通过。包装层、TUN、提供方、配置夹具合计 171 条通过事件，含子测试。独立子进程另行记录回环结果。|
|Android|离线 Gradle 8.13 的服务 254、应用 43、公共模块 45 项 JVM 测试全部通过。未跳过 JVM 用例。仅跳过重复编译 Flutter Debug 的构建任务。Gradle 和插件迁移提示仍在。|
|安装包|版本码 1793167360。1,032 个负载条目签名前后核对一致。包名、旧 QA17 证书、架构、对齐、内部更新文案与隐私标记检查通过。云端无已连接 Android 设备，未安装。|

回退单项设置时，先恢复跟随并试算，确认所选订阅、实际目标和凭据来源。不要用旧包规避身份冲突。代码回退可先撤销表单改动 c0c11612 并重建清单，保留 1d5c2d02 的重放保护。撤销后者会失去新增的身份核对，若必须回退，应先停用相关覆写并单独验证，避免在不同版本间直接沿用敏感记录。
