# 协议与规则编辑复核

本页记录任务 20–23 中的控件、草稿和序列化检查。测试输入为合成数据。测试只使用本地配置，没有读取订阅、连接代理、加载远端提供方或启动监听。

## 从固定版核对分支

以 `core/Clash.Meta` 的 `0455d0d` 为准。出站按 `adapter/parser.go` 和 `adapter/outbound` 选项结构，入站按 `listener/parse.go` 和 `listener/inbound`，组按 `adapter/outboundgroup/parser.go` 核对。表单必填项以解码标签及部分构造条件为依据。提供方另看 `adapter/provider/parser.go`、`rules/provider/parse.go` 和两处 `provider.go`。HTTP 和文件声明可包含本地备用内容，HTTP 缓存路径由应用托管。

规则对照 `rules/parser.go`、`rules/common/base.go` 和 `rules/logic/logic.go`。普通规则、末尾是策略的复合规则、没有独立策略的嵌套条件、classical 规则和 DNS 过滤规则分别处理。嵌套编辑最多检查 64 层。无法安全拆分的表达式保留原文，禁止从该表单写入。正则语法、GeoData 和外部资源仍须由内核核对。

## 用例与证据

| 用例 | 输入与裁决 |
| --- | --- |
| C1 · 协议 | `runtime_protocol_matrix_test.dart` 独立列出 28 类出站、20 类入站、4 类组。与目录核对分支集合，逐项检查表单可接受的样例、删除每个必填项、重名、切换类型、切回和往返。另查 Mieru 端口互斥、TUIC 认证、TLS 依赖、安全配置冲突、传输和插件分支。 |
| C2 · 组与提供方 | 三组间接成环、无效成员、空组、包含全部、备用策略。两种提供方均检查 file、http、inline 三个来源，覆盖必填、切换、非法内容类型、HTTP 托管及本地备用内容。规则提供方切换行为时隔离旧内容。 |
| C3 · 规则 | 37 种规则逐一经表单与 YAML 往返，切换类型再返回，拒绝缺目标、缺匹配值和未知参数。另测多层 AND、OR、NOT、SUB-RULE、含逗号的正则、子规则环、失效引用、数值越界及未知语法。 |
| C4 · 叶子 | 按 `field-inventory.tsv` 构造真实类型的父容器。使用 `RuntimeFieldSpec` 和 `RuntimeFieldControl.parse` 读原值、改值、编码并重新读表单，再从 JSON 兼容的 YAML 修改回来。普通 YAML 编码不能无损保存时采用运行页相同的 JSON 回退。 |
| C5 · 编辑动作 | `runtime_protocol_editor_test.dart` 从搜索结果打开协议页，改端口、切 SOCKS5 到 HTTP、切回、取消、重开、填写和写入草稿。核对旧密码、扩展和未填写的字段没有迁入。对已有对象取消和确认整项恢复，对无上层原值的新行确认移除并保留相邻行。逐层修改 AND 中 NOT 下的目标端口，保留兄弟条件和其他规则。未知规则禁写。 |
| C6 · 共用入口 | `runtime_controls_test.dart` 和 `runtime_review_test.dart` 另查监听器创建、引用筛选、动态键、弱类型、单位换算、精确路径、规则提供方、敏感字段遮罩和重排后的预计值。`runtime_inventory_test.dart` 比对目录、解码分支与回读上限，并检查托管父级下传。 |

C4 对 1,261 条路径逐条归类。15 条始终由平台托管，249 条可为容器，1,000 条可为标量，后两组有 3 条交集。展开出站、入站、组和插件的不同解码分支后，共有 2,357 次叶子往返。托管的 `tun/dns-hijack`、`tun/route-address` 元素继续只读。提供方的 `path` 另按实际来源检查。统计表示控制器和序列化覆盖，不代表逐次点击、每种条件组合均可用或实际运行消费。叶子合成样例只改变一个局部值，不对整个配置的可启动性作推断。

## 操作与回退

- 复杂对象用专页，字段选择用底部弹层。组内成员可在更多操作中上移、下移或移除。切协议只继承具名对象的名称。未迁移项显示字段名，未知扩展合并提示。旧稿只在当前页面内保留，切回时恢复。退出前以「写入草稿」确认当前分支，保存仍遵循共用草稿流程。
- 同分支按变动路径写入，未触及的同值固定保留。单项固定、恢复和移除沿用共用字段详情。整项恢复需确认。上层同名条目不唯一时不提供按名恢复。订阅自身切协议时的覆写重放由共用草稿逻辑处理。
- Flutter 组件样张在本次复核目录 `shots/controls`。灰黑、蓝白各明暗两档，协议和规则各用 320 dp、1.35 倍文字及 384 dp、默认文字，另有 384 dp 的 TLS 弹层，共 20 张。320 dp 蓝白深色初稿中的密码遮罩换行已改为固定四点，复看保持单行。组件图不能证明手机输入法、辅助功能或系统窗口表现。
- 这组控件没有增加存储格式。回退时成组恢复 `runtime_controls.dart`、`runtime_field_spec.dart` 及四个协议和规则部件，同步撤回 `runtime_view.dart` 和 `runtime_fields.dart` 中的对应入口、关联测试与目录更新。保留用户资料与已保存覆写，继续使用兼容读取。

## 复查命令

在仓库根目录使用 Flutter 3.44.1，以下五个文件合计 46 项通过。普通测试只比较清单。仅在核对解码或消费变化后单独设置 `SLCLASH_RECORD_FIELDS=1` 运行清单测试，再去掉该环境变量执行以下命令。

```sh
flutter test --no-pub --dart-define-from-file=tool/ui_profile.json -r expanded -j 2 \
  test/mihomo/runtime_inventory_test.dart test/views/runtime_protocol_matrix_test.dart \
  test/views/runtime_protocol_editor_test.dart test/views/runtime_controls_test.dart \
  test/mihomo/runtime_review_test.dart
```

这些断言无法确认密钥、证书、远端资源、协议协商、端口实际绑定、系统权限和网络请求。真实环境仍须另验。

## 7352 可见性补查

[分支遍历测试](../../../test/views/runtime_protocol_walk_test.dart)挂载真实协议编辑器，在 320 dp、文字 1.3 倍下逐屏滚动。52 个分支的基本草稿全部通过。每一项检查当前分支应出现的首层字段能滚到屏幕内、中心可命中、非托管项有操作入口。核对 25 个已知非零解码初值出现在正确行，滚动后源对象不变。未展开条件未满足的字段、未逐一操作所有后续弹层。字段录入与 YAML 往返仍分别由 C1–C4 核对。

[独立 TUIC 监听的初值样张](screens/listeners/decoder-tuic.png)使用合成字段。未设置的解码初值仅作说明，保留原文缺省。显示时按字段所在的协议和对象取值。数值与单位整行展示，具体来源见[解码器记录](consumers.md#7352-按协议拆分)。

在 [e2780722](https://github.com/songzhengpei/Slclash/commit/e2780722) 补查别名。监听项的大小写和下划线按固定内核解码器处理，策略组只合并大小写。标准键优先，只有一个兼容键时提示核对原字段，有多种拼法且缺少标准键时显示未核实。兼容键和显式 null 不再显示缺省初值。TUIC 的 1,500 是解码初值，下游还会限制为含协议开销最多 1,400 字节。预览不重写订阅。独立认证风险判断也采用同样的键名规则。

## 7356 分流规则的内核验证

[独立子进程测试](../../../core/runtime_rules_matrix_test.go)与 [Flutter 规则测试](../../../test/views/runtime_protocol_matrix_test.dart)使用相同的 37 个分支。每个分支先核对合法输入与缺失目标，再用固定内核的配置解析器创建实际规则。逐条调用 Match，37 个正例检查命中与出口，36 个反例检查不命中。无条件 MATCH 没有反例。子规则、布尔组合和本地规则提供方使用真实解析器。ASN 样本采用库中可匹配的编号。

为避免影响用户配置，内核测试在临时目录使用仓库内置的地理与 ASN 数据副本，资源下载地址设为不可联网的 scheme。域名和 IP 仅作为匹配输入，不向对应站点发请求。此验证不改变正式试算的离线约束。手机进程名、UID、入口信息是否由系统正确提供，整份订阅的规则顺序和实际网络出口仍需另外验证。

```sh
(cd core && CGO_ENABLED=0 go test -count=1 -run '^TestBundledRuntimeRuleMatrix$' .)
```
