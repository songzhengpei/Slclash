# 极简与完整订阅的出站核对

适用于本轮 09、13、14。组件和内核测试都使用合成数据。真实订阅、手机 VPN 交接和外部网络仍待设备复核。

## 操作与语义

1. 配置页打开订阅预览。顶部仍可查找 YAML，查找期间收起出站行。摘要和只读 YAML 来自同一次 `getProfile(preview: true)`，沿用运行配置预览的设置快照与 TUN 参数。订阅原文指来源文件字节，界面依据是从这些字节解析的配置和合成后重新编码的 YAML。只有规范化结果时提示未知字段未核实，禁用快捷写入。浏览不触发节点测速、提供方更新或脚本执行。
2. 当前订阅可从预览详情进入运行配置。选择「预计出站」检查模式、订阅与预计规则数、首个 MATCH 的目标和可用证据。规则模式没有规则或未命中时，普通请求回落直连。直连模式、全局模式和已有 MATCH 均不提供追加入口。显式 MATCH,DIRECT 与未命中直连分开显示。普通分流不涵盖指定代理的入站、子规则或特殊重匹配，UDP 也可能跳过不支持它的目标。
3. 选择「保持原样」、系统返回或取消确认都不修改草稿。确认「写入草稿」只在本订阅规则末尾追加一条 MATCH，仍需在运行配置「查看修改」中预检和保存。只提供规则文本可以无损引用的节点和有代理路径的策略组，不用动态成员名生成规则。候选依据为配置声明，动态内容未核实，可达性仍未知。
4. 追加前已有的规则保持顺序。仅末尾多一条 MATCH 时，「恢复跟随规则」恢复继承的规则并保留其他字段。已有其他本地规则修改时，改走完整规则编辑。上游规则列表改变后，沿用运行覆写的有序列表基线校验。冲突时保留上游有效规则，提示核对，避免继续追加。
5. 完整订阅区分已保存选择、声明的默认选择、动态成员、空组回退和回读。选择在静态组消失时提示，不把动态提供方尚未核实的成员判成失效。加载后只有回退目标时单独标记，过滤可能使其来源无法唯一确定。负载均衡取决于具体流量，不推断其固定出口。

## 回读边界

- `core/common.go` 在 Mihomo 为依赖关系调整组顺序之前记录声明序号。序号表从 DIRECT、REJECT、REJECT-DROP、COMPATIBLE、PASS、PASS-RULE 开始，之后为节点和策略组的 YAML 声明顺序。隐式 GLOBAL 组单独占回包末位。
- `core/effective_runtime.go` 沿用锁和活动配置摘要，在最多 512 个声明组时提供组样本。只调用无需 touch 的成员读取和 Selector 选择读取。动态成员即使与静态节点同名也只返回动态标记，不传节点名、提供方链接、密码或组名。回包缺失、组数不符、版本变化、草稿未提交或样本过期时，不将旧索引映射到新列表。
- 运行模式、解析规则数和组样本各有独立口径。数量无法证明规则内容相同，选择也无法证明某次请求经过该出口。请求证据需看具体连接。参考固定版 Mihomo 的 `rules/common/base.go`、`tunnel/tunnel.go`、`adapter/outboundgroup/parser.go`、`groupbase.go`、`selector.go` 和应用的 `core/candidate_dependencies.go`。

## 自动化证据与回退

| 证据 | 验证内容 | 限制 |
| --- | --- | --- |
| `test/mihomo/outbound_plan_test.dart` | 生产合成、序列化和重放、撤销、上游规则更新、未知键保全、组重排、空组、回退、动态与选择消失 | 合成源与规范化输入，不代表设备数据库重启 |
| `test/views/runtime_outbound_test.dart` | 运行配置入口，保持、取消、确认、恢复、过期、空态、返回、预览同源和四套主题窄屏 | Flutter 组件测试，回读为合成样本 |
| `test/views/profiles/yaml_preview_test.dart` | 只读编辑器、查找、失败重试及迟到结果 | 不启动真实 VPN |
| `core/outbound_test.go` | 隔离子进程通过真实 mixed 监听向两个本地 HTTP 服务发出受控请求。核对空规则直连、追加 MATCH 后经代理、恢复直连、嵌套组、同名动态成员、空组回退、显式选择、选择丢失与隐私标记 | 仅测试本机 TCP，传入手工合成 YAML，未串接 Android 保存事务 |

Flutter 验证使用 `flutter test --no-pub --dart-define-from-file=tool/ui_profile.json test/mihomo/outbound_plan_test.dart test/views/runtime_outbound_test.dart test/views/profiles/yaml_preview_test.dart`。Go 验证在应用了项目补丁的固定版副本运行 `CGO_ENABLED=0 go test . -run 'TestOutboundLoopback|TestBoundedReadback|TestAdditionalParsedEvidence' -count=1`。

回退时恢复运行配置的模式行，移除预览附加行和组样本。未加入新的默认出站存储格式，已保存的 MATCH 沿用原有本订阅规则覆写，撤销需由用户确认恢复跟随。禁止以改写来源文件作为回退手段。
