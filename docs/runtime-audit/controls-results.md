# 05 运行配置表单 · 自动验证

范围为[字段列表与详情](../../lib/views/config/runtime_fields.dart)、[编辑控件](../../lib/views/config/runtime_controls.dart)、[字段匹配](../../lib/views/config/runtime_field_spec.dart)和[候选表生成器](../../tool/runtime_schema.py)。使用 Mihomo 子模块 `0455d0d` 和合成配置，未读取私人订阅、启动内核、开放监听、下载资源或修改设备设置。

## 字段覆盖

生成器读取 RawConfig、协议选项及解析器分支，产出[字段表](../../lib/services/mihomo_config/runtime_schema.dart)。65 个顶层键、94 条对象路径、1,104 个候选字段、157 条集合元素类型按不同口径统计，存在重叠。字段表只说明表单如何找到字段，不代表对应功能已在 Android 运行。

|场景|代码与自动验证|仍需复核|
|---|---|---|
|协议、监听、代理组|逐一遍历 28 个出站、20 个入站、4 种组的类型选项和顶层候选类型。按 `type` 筛选，保留源内额外字段。单测核对 WireGuard 嵌入结构、SS 插件、监听用户类型以及 `smux.brutal-opts` 层级。组件实测新增 SOCKS 监听、编辑 SOCKS5 节点|并未逐协议构造最小可运行实例。生成器按 Go 源码标签提取，编译标记、必填项、跨字段互斥、协议扩展和运行能力须另验|
|动态键与对象|全部候选路径和集合路径经过通配符匹配测试。带斜线及点的提供方名称、HTTP 头、内联节点、子规则、DNS 策略沿用原键。组件测试新增 TLS 嗅探与端口列表、搜索精确置顶、取消缺失祖先对象的编辑。现有未知键与显式空值保持不变|特殊别名、新的解码器分支需随内核升级核对。未知字段保留通用类型输入，不能据此认定内核读取|
|时间|手工对照固定版消费者标注 57 条时间或时长路径。测试验证单位对应的候选类型、DNS 秒转毫秒只换算一次、负值、溢出及重新进入编辑器。零值保留|未逐项验证实际计时。Go duration 字符串和未确认单位的扩展继续作为原始字段编辑|
|端口与地址|混合端口允许 0，其他顶层监听 0 表示关闭。逐项检查范围、监听多段表达式、嗅探单段、TUN 冒号格式提示与 CIDR。倒序范围会提示用户修正，表单不会静默交换端点|尚未验证设备端口占用。部分弱类型、特殊端口表达式或地址简写需原样通过 YAML 编辑。实时检验冲突由提交链路负责|
|DNS 与分流|区分解析协议和地址参数，处理单值或列表。规则类型列表来自 37 个解析分支。测试覆盖正则及逻辑条件中的逗号、MATCH、附加参数、无目标的 classical 规则提供方和 fake-ip 规则候选。500 个合成节点中检索并选择目标|引用候选来自当前草稿。提供方远端内容、实际匹配和分流效果未验。没有替代保存前的协议与引用校验|
|草稿与隐私|图形修改在 YAML 编辑器收到同一份内容，调用编辑器保存回调后再从表单读回，取消后草稿不变。动态账号、凭据行和详情路径使用哨兵验证。灰黑、蓝白浅深色组件覆盖 320 与 384 dp，窄屏使用 1.3 倍页面文字|软键盘、实际 YAML 输入、无障碍、长列表帧时和设备视觉未验。草稿、原始 YAML 可能包含敏感信息，勿公开分享。持久化、预检、跨订阅重放及回退需看对应事务测试|

## 类型与单位依据

- [结构解码器](https://github.com/songzhengpei/Clash.Meta/blob/0455d0d28c4526937380505153e65a843d8612e8/common/structure/structure.go)允许协议字段进行有限的弱类型转换。测试使用 `udp: 1` 和字符串端口。原样确认保留数值开关与带引号端口，改动开关写入布尔值。未穷举进制、浮点截断、极大无符号整数或特殊别名。不同类型的既有对象不会因切换协议自动清空。
- [保活](https://github.com/songzhengpei/Clash.Meta/blob/0455d0d28c4526937380505153e65a843d8612e8/hub/executor/executor.go)与 [TUN 超时](https://github.com/songzhengpei/Clash.Meta/blob/0455d0d28c4526937380505153e65a843d8612e8/listener/sing_tun/server.go)按秒，[NTP](https://github.com/songzhengpei/Clash.Meta/blob/0455d0d28c4526937380505153e65a843d8612e8/ntp/ntp/service.go)按分钟，[地理数据更新](https://github.com/songzhengpei/Clash.Meta/blob/0455d0d28c4526937380505153e65a843d8612e8/component/updater/update_geo.go)按小时。[DNS IPv6](https://github.com/songzhengpei/Clash.Meta/blob/0455d0d28c4526937380505153e65a843d8612e8/dns/resolver.go)和[健康检查超时](https://github.com/songzhengpei/Clash.Meta/blob/0455d0d28c4526937380505153e65a843d8612e8/adapter/provider/healthcheck.go)按毫秒，检查间隔按秒。
- 同名键按完整路径区分。例如 ShadowQUIC 节点的 [keep-alive-interval](https://github.com/songzhengpei/Clash.Meta/blob/0455d0d28c4526937380505153e65a843d8612e8/adapter/outbound/shadowquic.go) 按毫秒，顶层按秒。[Reality](https://github.com/songzhengpei/Clash.Meta/blob/0455d0d28c4526937380505153e65a843d8612e8/listener/reality/reality.go) 的时间差按微秒，TLSMirror 标注为 nanoseconds 的字段按纳秒。Hysteria2 的 [hop-interval](https://github.com/songzhengpei/Clash.Meta/blob/0455d0d28c4526937380505153e65a843d8612e8/adapter/outbound/hysteria2.go) 保留秒数范围字符串。协议实现可能采用默认值、钳制或忽略字段，显示单位仅代表输入。
- [规则拆分](https://github.com/songzhengpei/Clash.Meta/blob/0455d0d28c4526937380505153e65a843d8612e8/rules/common/base.go)、[classical 限制](https://github.com/songzhengpei/Clash.Meta/blob/0455d0d28c4526937380505153e65a843d8612e8/rules/provider/classical_strategy.go)和 [DNS 规则模式](https://github.com/songzhengpei/Clash.Meta/blob/0455d0d28c4526937380505153e65a843d8612e8/config/config.go)分别核对。复杂表达式仍在匹配条件输入框编辑，未做递归条件构造器。

## 复验

在仓库根目录执行。字段表检查和定向 Dart 静态检查通过。定向 Flutter 测试共 30 项通过，其中控件专项 17 项，原运行页 13 项。用例详见[控件专项](../../test/views/runtime_controls_test.dart)和[原运行页用例](../../test/views/runtime_view_test.dart)。

```sh
python3 tool/runtime_schema.py --check
dart analyze lib/views/config/runtime_fields.dart lib/views/config/runtime_controls.dart lib/views/config/runtime_field_spec.dart lib/services/mihomo_config/runtime_schema.dart test/views/runtime_controls_test.dart
flutter test --no-pub -r expanded --concurrency=2 test/views/runtime_controls_test.dart test/views/runtime_view_test.dart
```
