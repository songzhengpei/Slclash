# 7363 · 看懂节点的 UDP 设置

[交付与校验](README.md) · [独立复核](independent.md) · [7362 的实际收发测试](udp.md)

进入「工具 → 运行配置」，选当前订阅，打开节点或提供方里的内联节点。修改「UDP 传输」中的开关、编码或版本，先看这一组上方的预计结果。点「写入草稿」后仍需试算、保存和应用。返回取消不改草稿。也可以从搜索进入单项，或继续用 YAML。

## 同一个开关，为什么结果不同

|场景|7362|7363|
|---|---|---|
|VMess|编码和开关分散在其他设置里。|集中显示编码、PacketAddr 和 XUDP。开启 UDP 后，XUDP 开关或编码 xudp 优先，其次是 PacketAddr，最后是常规 UDP。|
|VLESS|容易把关闭 XUDP 理解成一定不用 XUDP。|解释默认走 XUDP。编码 packet 或 packetaddr 优先。其他编码下，开启 XUDP 或未开 PacketAddr 时走 XUDP。即使编码填 xudp，单开 PacketAddr 仍可走 PacketAddr。|
|Shadowsocks|用户要自己查 UDP over TCP 对应哪个版本。|版本用菜单选择，默认和 0 对应 v1。kcptun 强制使用这种封装，节点还需开启 UDP。会分别提示提供方覆写和未开启的情况。|
|TUIC|单看 quic 和 native 难以判断差异。|摘要用「单向流」「数据报」。前者每包一条 QUIC 单向流，后者使用 QUIC 数据报。开启 UoS 时优先显示封装版本，保留原转发设置。|

开启 smux 且未限制为仅 TCP 时，提示由多路复用接管 UDP。下面保留节点预设。Shadowsocks 和 TUIC 的封装版本即使在关闭时也会经过构造器检查。0、1 取 v1，2 取 v2。未编辑的兼容拼写和带引号的版本沿用原值，选择新版本时写整数。对未识别的标量，回显、菜单及读屏隐藏原值，可保留或改选。异常嵌套结构仍需单独核对。

内联节点先看提供方的类型排除和同名顺序，再看静态覆写。已知会被排除的节点不再用其非法版本拦住整份配置。正则筛选或覆写表达式可能改变结果时显示待核实，预检不代执行表达式，交由内核判断。账号和请求头仍有独立安全检查。原订阅保持不变，未新增存储格式或内核补丁。

## 同屏对照

左侧为 7362，右侧为 7363。均使用合成节点和 Flutter 组件渲染。入口图展示打开时的位置，详情图对齐 UDP 设置附近。320 dp 深色放大到 1.3 倍，384 dp 浅色用默认字号。

![TUIC 窄屏深色对照](screens/packets/tuic-320.png)

![VMess 浅色对照](screens/packets/vmess-384.png)

|协议|320 dp 入口|320 dp 详情|384 dp 入口|384 dp 详情|
|---|---|---|---|---|
|VMess|[对照](screens/packets/vmess-320-top.png)|[对照](screens/packets/vmess-320.png)|[对照](screens/packets/vmess-384-top.png)|[对照](screens/packets/vmess-384.png)|
|VLESS|[对照](screens/packets/vless-320-top.png)|[对照](screens/packets/vless-320.png)|[对照](screens/packets/vless-384-top.png)|[对照](screens/packets/vless-384.png)|
|Shadowsocks|[对照](screens/packets/ss-320-top.png)|[对照](screens/packets/ss-320.png)|[对照](screens/packets/ss-384-top.png)|[对照](screens/packets/ss-384.png)|
|TUIC|[对照](screens/packets/tuic-320-top.png)|[对照](screens/packets/tuic-320.png)|[对照](screens/packets/tuic-384-top.png)|[对照](screens/packets/tuic-384.png)|

另查窄屏菜单的选项和未知值保护。TUIC [中文](screens/packets/tuic-relay-zh.png) · [英文](screens/packets/tuic-relay-en.png)，VLESS [中文](screens/packets/vless-encoding-zh.png) · [英文](screens/packets/vless-encoding-en.png)。

## 可以复验到哪一步

- [同一组 28 个样本](../../../core/testdata/runtime_packet_modes.json)在 [Flutter](../../../test/views/runtime_packet_spec_test.dart) 核对直接节点和内联节点的解释，在 [Go](../../../core/runtime_packet_modes_test.go) 调用固定版 ParseProxy 检查构造结果和可读取的 UDP、XUDP、SMUX、UoT 能力。另外用 ParseProxyProvider 检查 7 个筛选样例，包括类型大小写、下划线、正则、同名去重及排除顺序。Go 包含子测试共 209 项通过，无跳过。
- [编辑流程](../../../test/views/runtime_packet_flow_test.dart)与[单项菜单](../../../test/views/runtime_packet_controls_test.dart)覆盖搜索、改选、取消、协议切换、保留原值和放大文字。可用下列命令重跑。在含仓库 24 个补丁的独立构建目录执行 Go 测试。
- 构造器不能证明远端接受了指定版本。界面结果只描述当前草稿。实际收发的独立证据及限制见 [7362 验证](udp.md)。未使用真实订阅发起外部连接，未完成 Android 实机网络、系统读屏、长期运行或升级验收。
- 若要回退这组改动，同步撤回 901378bb、7e758a2b、0cfedc8c 和 9f575bd3。保留用户原文、已保存覆写和 7362 的收发修复。

```sh
bash tool/runtime_consumers/test_host.sh --dart-define-from-file=tool/ui_profile.json \
  --dart-define=SLCLASH_UI_BUILD=1793167363 test/views/runtime_packet*test.dart \
  test/views/runtime_protocol_matrix_test.dart test/mihomo/runtime_preflight_test.dart
(cd core && CGO_ENABLED=0 go test -buildvcs=false -count=1 -run '^TestPacket(ModeConstruction|ProviderSelection)$' .)
```

## 额外的界面检查

[弹窗检查](../../../tool/runtime_consumers/protocol_dialogs_test.dart)在 320 dp、放大 1.3 倍下按分支轮换中英文和明暗配色。逐个打开和取消 28 种节点、20 种监听、4 种策略组，以及两类提供方各三种来源的第一层控件。58 个分支共检查 1,242 个入口，检查打开后原路由退居下层，返回后原路由可用、草稿与键顺序不变。条件字段另提供可见所需的开关组合。该数包含同名项在不同协议下的重复检查，不表示所有嵌套项、输入值或真机手势都已验证。

```sh
bash tool/runtime_consumers/test_host.sh --dart-define-from-file=tool/ui_profile.json \
  --dart-define=SLCLASH_UI_BUILD=1793167363 tool/runtime_consumers/protocol_dialogs_test.dart
```
