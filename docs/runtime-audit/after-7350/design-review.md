# 7350 后续界面独立复审

**首轮结论为局部通过，保存确认待复核。** 本轮按 [R42 联合评审](../../ui-renewal.md#同批页面一起验收) 先看整屏，再核对生产入口。参照 [7350 工具页右屏](../qa17-7350/tools-light.webp) 与 [原运行配置中屏](../qa17-7350/runtime-dark.webp)。图名均指本轮本地合成样张，未使用私人订阅。本文没有实机或发行结论。

## 样图与取舍

|路径与抽查图|结论与复验重点|
|---|---|
|[运行首屏与差异](readings.md) · `readings/gray-light-384`、`gray-dark-320`、`blue-light-320`、`previous`、`differences`|首屏通过。单层列表保留圆端图标、短值和整行箭头，窄屏值落到标题下。上一版 7999、当前预计 7892 与草稿 8411 可区分。差异 4 项之下另列「仅数量相同」，建议在组标题说明未计入。窄屏末项需滚动。|
|[极简订阅](outbound.md) · `outbound/preview-blue`、`minimal-light`、`options-dark`、`empty-blueDark`、`confirm-light`|层级通过。只读预览能找到未命中直连，选择与保持原样有主次。无候选时给原因。追加 MATCH 明示仅本订阅、规则末尾和写入草稿。仍需经过保存前确认。|
|完整订阅 · `outbound/complete-dark`|分组通过。已有 MATCH、解析条数、策略组当前选择、空组回退和负载均衡分开。刷新后冲突、重做与单项恢复尚缺连续操作返图。|
|DNS 与 IPv6 · `ports/grayBlack-light-384-dns`、`blueWhite-light-320-dns`|首轮字体缺字，重出后通过。订阅请求开启、受内核限制预计关闭、VPN 计划开启分别可读，预设降灰。应保留上游请求，解析值不代表某次查询。|
|混合端口 · `ports/grayBlack-light-384-basic`、`blueWhite-dark-320-port`、`grayBlack-dark-384-port`、`readings/port`|首轮端口按钮为方框，退回样张。补齐字形后「取消 / 提交」可辨，说明配置避让与实际监听未核实，通过。运行详情已折叠相同来源层。建议端口专页首步改为「核对修改」，按下后仍要试算。|
|[VPN 与系统代理](android.md) · `android/grayBlack-light-384-settings`、`grayBlack-light-384-device`、`blueWhite-dark-320-tun`、`readings/vpn`|层级通过。设备设置标明订阅共用，排除域名无预览和计数。配置块 1400、接口计划 9000、建立与接管、系统观测未知可区分。代理未附加的原因和应用规则跳过数可见。地址、应用清单留在详情之外。|
|专业编辑 · `controls/grayBlack-light-384-protocol`、`blueWhite-dark-320-protocol`、`grayBlack-dark-384-tls`、`blueWhite-light-320-rules`|首轮窄屏密码占位末点独占一行。返图已改成四点，必填项集中分组，TLS 移除与确认分开，规则子页有完成入口。所列样张复验通过。各协议可用性、未知字段往返仍按 D1–D4 分项验证。|
|定版参照 · `dashboard/grayBlack-light-384-before`、`blueWhite-dark-320-before`|未连接样张可见圆章、点阵、文字启停、模式槽和底栏。这里只用作布局参照，未覆盖连接、暂停和长按编辑。|

## 从入口核对保存确认

- [运行配置](../../../lib/views/config/runtime_view.dart) 在草稿有改动时显示「撤销草稿 / 查看修改」。[基本配置](../../../lib/views/config/basic_review.dart) 和 [DNS 预设](../../../lib/views/config/dns_review.dart) 也接入 [共同确认流程](../../../lib/views/config/runtime_trial.dart)。未选订阅时运行配置提示回配置页选择，不会默认进入全局。
- 确认窗先离线试算。冲突或校验失败时隐藏保存，支持取消。敏感全局修改先选来源，再核对影响。[提交前](../../../lib/providers/runtime_editor.dart) 再核对设置、订阅、来源版本、策略与会话。提交提示区分等待应用与启动后核对。这里的判断来自代码阅读。
- 首轮退回最终确认看不出敏感接收范围、无候选时无解释、脚本长名单缺少滚动、具名行重排与恢复跟随容易漏读。源码复查已见所选来源的脱敏编号、无可确认来源提示、可滚动脚本确认、[具名行旧新序号](../../../lib/services/mihomo_config/runtime_edits.dart)和逐项恢复说明。仍需核对混合普通与敏感修改时的阅读顺序、屏幕键盘及动态键隐私。
- 外观建议统一运行字段、出站和保存弹窗。所见运行端口与出站样张标题靠左，专页端口按 R53 居中且有背景磨砂。保留专页端口作同屏参照，勿调整全局色板或底栏。
- [现有试算测试](../../../test/mihomo/runtime_trial_test.dart) 中单独构造的 `TrialSummary` 只能验证摘要。传入 `RuntimeView.preview` 后的「查看修改」会走返回草稿的简化确认。出站的「写入草稿」图也不能证明最终确认窗可用。应使用真实弹窗配合合成试算结果，再查加载取消、敏感范围、脚本跳过、冲突、失败及重新核对。

## 设备与后续验证

在同机 ARM64 Profile 上先核对 384 dp 灰黑首屏、工具四捷径与底栏，再测 320 dp、120% 字号、英文长文、键盘、读屏、减弱动效和系统返回。超过 120% 的组件压力样张单列。弹窗核对标题、整面材质、按钮热区和末项可达性。用可丢弃的合成配置走完刷新 A、修改 B、再次检查 A、撤销 A，分别核对取消、失败和恢复。VPN 授权与撤销、服务重建、真实监听、系统代理、DNS 查询及单次请求出口需设备与受控端点另行取证。最终取舍由用户实机确认。
