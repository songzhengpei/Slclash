# 7361 · 节点账号、认证与证书

[构建源码 f69ac701](https://github.com/songzhengpei/Slclash/commit/f69ac7016755e97c0876972efc1795f5369c00b0) · [体验包与校验](README.md) · [任务状态](tasks.csv) · [复核记录](independent.md)

**升级时请留意敏感覆写冲突。** 用旧版给 HTTP、SOCKS5、SSH、GOST Relay 或 TrustTunnel 保存过密码等敏感设置时，旧记录可能缺少确认账号、证书和目标的依据。更新后暂停重放这些记录。先核对当前来源和目标，再重新设置或恢复跟随。保留订阅原文和冲突记录。

## 界面变化

从工具进入运行配置，选择出站节点或提供方的内联节点，点类型打开协议编辑器。也可以直接搜索某个字段。下图均是 Flutter 实际页面，左侧 7360，右侧 7361。浅色为 384 dp，深色为 320 dp 配合 1.3 倍字号。使用合成输入和测试字体。

|页面|改前|改后|左右对照|
|---|---|---|---|
|SSH|登录私钥与服务器身份容易混淆。|必填项后先显示身份验证。区分登录私钥、解锁口令、服务器公钥及算法。未绑定主机公钥时提示风险。|[浅色](screens/accounts/ssh-384.png) · [深色](screens/accounts/ssh-320.png)|
|HTTP|账号、密码、TLS 和请求头分散显示。|说明自动 Basic 需要两项齐全。自定义认证头与账号并存时提示检查重复。关闭 TLS 前提示明文风险。|[浅色](screens/accounts/http-384.png) · [深色](screens/accounts/http-320.png)|
|SOCKS5|仅看到 TLS 开关，难判断是否覆盖 UDP。|说明仅填密码时不会请求认证，TLS 只保护 TCP。用户名和使用中的密码按 UTF-8 字节数核对。|[浅色](screens/accounts/socks5-384.png) · [深色](screens/accounts/socks5-320.png)|
|GOST Relay|用户名、密码在复用和网络参数下方。|两项排在一起，提示填任一项就会发送认证。标明转发与 smux 条件。|[浅色](screens/accounts/gost-relay-384.png) · [深色](screens/accounts/gost-relay-320.png)|
|TrustTunnel|错误的 ALPN 列表可以继续写入。|说明始终使用 TLS。切换 QUIC 后核对显式列表的 h3，关闭时核对 h2。允许空列表交给内核。|[浅色](screens/accounts/trusttunnel-384.png) · [深色](screens/accounts/trusttunnel-320.png)|
|TUIC|多个非标准拼写并存时误报令牌为空。|提示到 YAML 核对同名字段，避免错改令牌。|[浅色](screens/accounts/tuic-384.png) · [深色](screens/accounts/tuic-320.png)|

![SSH 登录和服务器身份的改前与改后](screens/accounts/ssh-384.png)

![窄屏切换传输后，错误的 ALPN 不能写入](screens/accounts/trusttunnel-320.png)

## 编辑与重放

- 多行私钥和证书原先会被单行输入框删掉换行。现在可点「粘贴原文」整段替换，也可使用菜单和键盘快捷键。保留 CRLF、LF 和结尾换行。默认遮罩，主动显示后可逐行改。已知 PEM 头被输入法压成一行时，拒绝写入并提示重新粘贴。原路径仍可编辑。
- 仅用户触发粘贴时读取剪贴板。未读到文本、取消、关闭、输入有新变化或返回太晚时，旧请求不能覆盖新内容。未修改系统剪贴板。自定义请求头即使叫 key 也不提供多行粘贴。HTTP 节点新提交的请求头名称和值均不得带换行。试算同时核对单字段、整行 YAML 和内联节点。
- 协议页和最终试算复用[同一组账号检查](../../../lib/services/mihomo_config/runtime_accounts.dart)。搜索编辑、YAML、全局选择及内联 payload 都检查实际提交内容。TLS 启用时客户端证书和私钥需配对，关闭时保留原文。只填密码的 SOCKS5 不套用发送时的字节限制。保留 SSH 的单一兼容用户名拼写，不重复创建 username。多种兼容键名并存且没有标准键时，提示核对。
- [重放保护](../../../lib/services/mihomo_config/runtime_edits.dart)双向核对。订阅更换账号、证书策略或相关转发方式后，已保存密码不会无声迁移。反过来，旧的 TLS 或认证头选择也不能套到更新后的新凭据上。HTTP 的 Proxy-Authorization 大小写变体单独参与核对，普通无关字段更新仍能重放。

## 本机网络实测

在应用了项目补丁的固定 Mihomo 副本运行。每个用例只连接本机生成的服务，地址、账号和证书均为测试数据。没有使用用户的节点或运行私人脚本。

|检查对象|观察结果|
|---|---|
|[GOST Relay](../../../core/runtime_relay_test.go)|先在 A 创建代理，再切到证书信任相反的 B，最后才拨号。旧版 TCP 和 UDP 的信任、拒绝四组都反转。应用层表单无法阻止内核临时读取全局根证书池。加入[最小补丁](../../../core/patches/mihomo/relay-trust.patch)后，A 信任的仍可握手，A 不信任的明确报未知证书。测试核对用户名认证帧及服务端应答。|
|[HTTP 与 TrustTunnel](../../../core/runtime_account_test.go)|HTTP 观察五种 CONNECT。凭据不全不自动发 Basic，完整时自动生成。单独的自定义头可发送。完全同名时 Basic 覆盖自定义值，大小写不一致时可能发两条。TrustTunnel 在 HTTP/2 下空账号和完整账号都发送 Basic。|
|[SOCKS5](../../../core/runtime_account_test.go)|通过 TLS 后，服务端对照仅填密码与完整账号两种请求，核对所选认证和请求目标。未测试实际 UDP 数据转发。|
|[SSH](../../../core/runtime_ssh_test.go)|本机创建一次性主机与登录密钥，验证主机公钥匹配、私钥优先、密码登录和不设公钥时的现行行为。公钥不匹配时必须明确拒绝并且服务端尚未收到账号认证。没有转发到外部目标。|

以上 17 种情况连续跑 5 轮，共 85 次通过。使用本机握手和请求验证，真实外部服务、设备输入法和 VPN 切换的结果仍待验。没有据此推断手机上曾泄露账号。

另用[内核收发检查](../../../tool/runtime_consumers/test_loopback.sh)对照 TrustTunnel 的 HTTP/2 和 QUIC。每种传输分别验证默认、ECH、双向 TLS、双向 TLS 配合 ECH，均覆盖顺序与并发收发，共 16 项通过。统计独立于上面的 85 次。连接及显式发包目标仅观察到本机 IPv4 回环和其 IPv6 映射表示。复验时从项目根目录运行 `CORE_DIR=/path/to/patched/core bash tool/runtime_consumers/test_loopback.sh trusttunnel`，需要 Linux、strace 和已缓存依赖。

## 复验与回退

在构建用的独立 core 副本中执行以下命令。保持子模块指向 0455d0d，补丁按项目清单应用。SSH 测试直接引用原有的 SSH 库，版本和 go.sum 未变。

```sh
SLCLASH_APPLY_FIXTURES=1 CGO_ENABLED=0 go test -buildvcs=false -count=5 -timeout=120s -run '^TestRuntimeConsumers$/^(relayTrust|sshIdentity|accountWire)$' .
```

组件和模型验证见[账号操作](../../../test/views/runtime_account_flow_test.dart)、[单项搜索](../../../test/views/runtime_account_spec_test.dart)、[直接与内联校验](../../../test/views/runtime_account_validation_test.dart)、[多行粘贴](../../../test/views/runtime_multiline_secret_test.dart)、[重放](../../../test/mihomo/runtime_account_replay_test.dart)和[逐订阅试算](../../../test/mihomo/runtime_preflight_test.dart)。

回退单项时先恢复跟随并试算，核对订阅、认证方式和证书后再应用。界面需回退时可还原 2a373ad5 与 eea63bae 中的展示层并重建清单，保留 f69ac701 对整行请求头的检查，保留 d6884a58 的预检和重放保护、cf348a23 的根证书隔离。不要通过降级绕过冲突。旧版链接保留供比对。

## 补齐三项历史跳过的检查

[26c4af2c](https://github.com/songzhengpei/Slclash/commit/26c4af2ce866658fb1cf35c247cad5c21a5a08ab)只改测试、合成快照和宿主机入口。安装包仍对应 f69ac701。之前两次整仓验证均标出了三个历史跳过，最后一次将三项都纳入执行。

1. **脚本。** Linux x86-64 上锁定的 flutter_js 已附带 QuickJS 动态库。原测试既未指定路径，也没有初始化 Flutter 测试绑定。[复验脚本](../../../tool/runtime_consumers/test_host.sh)从当前工程的包配置定位这份依赖，自动设置测试环境变量。原断言验证修改模式、写入对象和列表以及删除 hosts。仅运行仓库中的合成脚本。未设置宿主库路径时，普通 Flutter 测试仍会跳过这一项。
2. **未声明的顶层选项。** 原先只有一项跳过的空测试。现在 [Go 测试](../../../core/runtime_contract_test.go)用应用的实际规范化入口读取[合成来源](../../../test/fixtures/mihomo/synthetic_unknown_fields.yaml)，导出[桥接快照](../../../core/testdata/runtime_unknown.json)，核对当前固定内核确实没有传回这个键。[Flutter 测试](../../../test/mihomo/runtime_config_regression_test.dart)再用同一来源叠加桥接结果，核对原字段进入生成的 YAML，订阅原文未被修改。
3. **DNS 和 TUN 未声明字段。** 同样核对解析、合并、生成的边界。两处未知字段都不会进入强类型内核读数。应用保留原文和提交文档中的内容，无法据此声称内核支持这些选项。

在已应用项目补丁的独立副本中运行 Go 检查。内核变化时，先检查新增与丢失的字段，再决定是否更新快照。不要仅为测试通过而覆盖快照。

```sh
(cd core && CGO_ENABLED=0 go test -buildvcs=false -count=1 -run '^TestUnknownOptionBoundary$' .)
bash tool/runtime_consumers/test_host.sh test/mihomo/runtime_config_regression_test.dart
```

## 7361 验证范围

|验证层|已取得的结果|
|---|---|
|Flutter|启用锁定的宿主机 QuickJS 后，全仓 279 个测试文件、2,759 项通过，0 失败、0 跳过。静态分析无错误或警告，95 条提示与 7360 一致。|
|应用动作|[清单工具与证据](surfaces.md)核对 52 个路径编号、97 条动作、135 个不同的测试。工具自身 4 项通过。此处的 135 项包含在全仓结果内。|
|Go|应用包装层、TUN、提供方、配置夹具四包共 172 条通过事件，含子测试。固定副本 22 个补丁回放和契约检查通过，构建工具 10 项、Python 补丁检查 9 项通过。|
|Android|应用 43、服务 254、公共模块 45 项 JVM 测试通过，无跳过。这一轮在 2a373ad5 运行。之后的补充修改仅涉及 Flutter 预检、测试与记录。Gradle 与 Kotlin 仍有版本迁移提示。|
|交付|QA17 独立证书与 7360 一致，包名和版本码已核对。1,032 个负载条目签名前后一致，12 个 ARM64 原生库满足 16 KiB 对齐，隐私标记检查通过。安装包中已核对最后增加的 HTTP 头提示。ZIP 内 APK 与直链相同，三个公开文件均已回下载并验证。|

## 手机上最值得复核的动作

|操作|预期与检查边界|
|---|---|
|在同一订阅搜索节点的 TLS，再从节点表单打开|两处显示同一项。关闭 TLS 应能看到明文风险。取消修改后，原来的证书和开关不变。|
|用测试文本粘贴多行密钥，再点显示和隐藏，最后关闭|粘贴后先遮罩，主动显示才可读。检查输入法是否保留换行和滚动位置。关闭后不产生草稿改动。|
|给 A 订阅试改设置，再切至 B 并返回 A|核对来源、目标和作用域。B 不应读到 A 的敏感设置。改动仅在写入并确认后保存。若上游更换了目标，不应把旧密码自动交给新目标。|
|连接、暂停、恢复后切换网络|核对系统授权、VPN 状态和出口分别显示各自的最新结果。连接成功不能代替实际出口或应用内请求验证。|

这几项是设备检查建议。云端没有连接手机，也没有执行第 1、3、7 天连续观察或正式版和 Beta 的安装升级。
