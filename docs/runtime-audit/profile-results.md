# 代理、订阅和编辑器复核

对应[路由施工单](routes.md)。检查基线为 beta `3691ac91`，Flutter 3.44.1。仅用合成数据、内存替身和临时文件。保留 R28–R39 与 R47–R51 已定版的吸顶、列距、单层列表、弹层材质和读数位置。下表“自动”限于列出的断言，“静态”为代码分支核对。没有连接真机、拍摄屏幕、访问真实订阅、执行私人脚本或实测网络。每行仍需实机复验。

## 代理

|编号与入口|问题、动作及取消|自动与静态证据|待实机|
|---|---|---|---|
|P01 代理 → 展开、切列、长按|退出后首帧回调可能继续读页面状态，已加存活判断。保留单列降级、吸顶定位和长按全文，收起或关闭详情不换节点。|自动 [定位](../../test/views/proxies/list_layout_test.dart)、[奇数尾行](../../test/views/proxies/proxy_section_test.dart)、[折叠](../../test/views/proxies/proxy_fold_test.dart)、[长名与选中态](../../test/views/proxies/proxy_refinement_test.dart)。静态 [入口](../../lib/views/proxies/proxies.dart)。|长组连续反切，首帧跟随、吸顶和滚动中长按。|
|P02 代理 → 显示设置|路由说明混入了节点选择器的搜索。此页只有会话列数、排序和图标，点选即时生效，选默认恢复排序，未点选直接返回不改这些选项。未增加筛选入口或保存按钮。|自动 [设置选择、320 dp 与两倍字](../../test/views/proxies/proxy_sheets_test.dart)。[搜索无结果再恢复](../../test/views/proxies/renewed_empty_test.dart)覆盖的是首页节点选择器。静态 [设置](../../lib/views/proxies/setting.dart)。|排序后定位与返回滚动位置。|
|P03 代理 → 提供者 → 同步|原先读取失败也会打开上轮列表，批量同步包含文件来源，异常可打断整批。入口现检查就绪状态和订阅，刷新只处理 HTTP，标明更新中，单项失败继续其他项。离开后不弹批量错误，已发起的刷新可以结束。|自动 [空态、仅文件、更新中和四套色板](../../test/views/proxies/providers_sheet_test.dart)、[超时和换源拒收](../../test/services/providers/provider_readiness_service_test.dart)。静态 [刷新](../../lib/views/proxies/providers.dart)。|实际同步期间关闭、网络异常、同名提供者切源后重试。|
|P04 代理 → 组头或节点测速|顶栏实际只有提供者及设置。原单测与组测可重复发起，同一运行会话、节点和测试地址现共用在途请求。组测异常释放锁，过期批次不触发重排。保留原有运行身份校验。没有单独的取消按钮，离页不等于停止内核请求。|自动 [重复点击、同 ID 新会话先完成、旧请求晚到与失败重试](../../test/views/proxies/delay_lifecycle_test.dart)、[读数与加载](../../test/views/proxies/proxy_delay_pill_test.dart)。静态 [组头](../../lib/views/proxies/list.dart)。|断网和换配置后的实际读数、在途请求结束时间。|

## 订阅与覆写

|编号与入口|问题、动作及取消|自动与静态证据|待实机|
|---|---|---|---|
|S01 订阅 → 管理、更多|合并两处删除确认，确认后复核来源和更新时间，取消不调用删除。全部更新失败原会展示异常原文，改用简短提示。首点同步只开菜单。|自动 [空列表、首末菜单、取消删除、拖动与活动标记](../../test/views/profiles/profile_management_test.dart)、[工具栏](../../test/views/profiles/profiles_toolbar_test.dart)、[列表顺序](../../test/providers/profile_order_test.dart)。静态 [来源复核](../../lib/views/profiles/profiles.dart)。|多订阅切换、更新全部与删除后的文件及当前选择，仅用测试数据。|
|S02 管理 → URL 或文件，更多 → 编辑|修复零、负数、溢出间隔和无效网址。仅接受 HTTP(S)，关闭自动更新沿用原间隔。编辑替换时等待提交，失败保留草稿，退出放弃不再触发应用。文件改动后的两种保存选择明确是否关闭自动更新，遮罩返回不写。相同标签仍按订阅 ID 区分。|自动 [表单与极窄大字](../../test/views/profiles/profile_form_test.dart)、[文件校验失败和清理](../../test/models/profile_atomic_write_test.dart)、[来源提交](../../test/services/profile_source_mutation_test.dart)。静态 [取消选择器、保存及放弃](../../lib/views/profiles/edit.dart)。|软键盘实际遮挡、同名导入、选择器取消及失败后重试。|
|S03 管理 → 扫码|空结果原会取首项，错误码会直接退出，控制器与页面重复启动。改由扫码组件首启并订阅，拒权显示替代路径。图库取消留在本页，有效 URL 只返回一次，关闭不导入。|自动 [空码、无效码、文字 URL 和模拟取景操作](../../test/views/editor_renewal_test.dart)。静态 [权限、恢复和销毁](../../lib/pages/scan.dart)。|首次拒权、系统设置重新授权、图库取消、快速返回。|
|S04 更多 → 合成预览，编辑 → 原文|只读预览原只比 ID，同 ID 来源变化后也重新生成，旧结果作废。原文先校验再回填表单，校验失败不给出原始配置片段，外层保存才替换文件。搜索返回先收起，放弃不写。|自动 [换源、未知字段、只读、空白、失败和重试](../../test/views/profiles/yaml_preview_test.dart)。静态 [原文与合成入口](../../lib/views/profiles/preview.dart)。|大 YAML 的滚动与折叠、格式错误重试、保存后重新读取。|
|S05 当前订阅 → 节点列表|同 ID 换 URL 或更新时清空旧节点。按内核以名称寻址的方式合并重名项，保留首项与提供者叶子。收起不发起测速。|自动 [重名、换源、迟到、未测、失败、缓存回退和两倍字](../../test/views/profiles/profile_node_preview_test.dart)。静态 [运行时优先及分组回退](../../lib/views/profiles/profile_node_preview.dart)。|提供者真实下载后的叶子及同名节点切换。离线回退列表只证明可预览。|
|S06 覆写 → 脚本|重名项原无法辨认，仅重名时附脚本 ID。切模式保留选择，再点当前脚本取消选择。沿用即时更新及离开时申请应用，返回不会撤销已选模式。|自动 [重名、未选、选中、切模式](../../test/views/profiles/overwrite_renewal_test.dart)。静态 [脚本行](../../lib/views/profiles/overwrite/script.dart)。|无脚本、脚本运行失败后的回退和重开状态，未执行真实脚本。|
|S07 自定义 → 策略组|改名草稿曾作为删除依据，可能删掉另一组。改按原 ID 查已存名称，引用未解除时阻止删除。保存前检查重名、失效引用、直接与间接循环，修复向末尾拖动的索引。关闭保存提示保留草稿，明确放弃才退出。|自动 [改名、循环、引用与同名子规则](../../test/views/profiles/custom_validation_test.dart)、[多层弹窗](../../test/views/profiles/overwrite_sheet_test.dart)。静态 [删除及保存](../../lib/views/profiles/overwrite/custom/groups.dart)。|新增、跨组改名后重启核对持久化及所有引用。|
|S08 自定义 → 规则|修复拖到末尾越界、无内容 MATCH 被拒、空目标崩溃与失效目标能保存。补齐旧版单条删除确认，纠正快速填充对原规则空值的反向判断。取消批量删除保留原顺序，确认只移除选中项。|自动 [内存规则首项到底、全选、取消与确认](../../test/views/profiles/overwrite_renewal_test.dart)、[规则集、子规则、MATCH 与目标](../../test/views/profiles/custom_validation_test.dart)。静态 [规则提交](../../lib/views/profiles/overwrite/custom/rules.dart)。|持久化重启与最终合成规则逐条顺序、清空后恢复。|
|S09 媒体检测 → 切服务、开始、取消|启动异常或结束读缓存失败原可抛出并遗留忙态。失败保留已有结果并释放控件，不展示异常原文。进入及切项不自动请求，手动取消不改变定时健康观测。|自动 [分项、缓存、取消、读取失败与两倍字](../../test/views/profiles/media_check_controls_test.dart)、[来源隔离](../../test/common/media_check_source_test.dart)、[批次](../../test/services/providers/media_probe_batch_test.dart)。静态 [诊断统计](../../lib/views/profiles/media_check.dart)仅记模式、数量和原因。|长期观测、真实网络中断、后台切换和最终导出报告脱敏。|
|T18 通用编辑器、启动错误|查找与替换先关闭再返回。导入取消、空响应、读取失败或期间另有编辑均不覆盖草稿。错误页及剪贴板仅保留异常类型和最多 30 个 Dart 调用符号，去掉原始消息和路径。|自动 [320 dp、查找返回、保存、错误页与剪贴板哨兵](../../test/views/editor_renewal_test.dart)、[保存状态](../../test/pages/editor_app_bar_test.dart)。静态 [异步导入](../../lib/pages/editor.dart)。|长文本实际替换、键盘逐层返回、未保存确认和系统剪贴板。|

## 复验

首轮 252 项通过。补测删除确认时测试宿主未设置窗口尺寸，弹窗可用高度成负值。在测试中设置 384 × 854 后，管理、覆写、检测及提供者 41 项复跑通过。最后补入同 ID 换源与来源提交等用例后，第二条命令的 124 项通过。各轮重叠，不累加。定向 dart analyze 无错误或警告，订阅排序保留两条原有 onReorder 弃用提示。主题断言按具体文件记载，代理、提供者和表单合计覆盖灰黑与蓝白明暗。没有据此判定每页四种主题、动态色、纯黑、系统栏或软键盘均通过。

```bash
flutter test --no-pub -r expanded --concurrency=2 test/views/profiles/*.dart test/views/proxies/*.dart test/views/editor_renewal_test.dart test/pages/editor_app_bar_test.dart test/providers/profile_order_test.dart test/common/media_check_source_test.dart test/services/providers/media_probe_batch_test.dart
flutter test --no-pub -r expanded --concurrency=2 test/views/profiles/{profile_node_preview,profile_form,profile_management,overwrite_sheet,overwrite_renewal,yaml_preview}_test.dart test/views/proxies/{providers_sheet,proxy_sheets,delay_lifecycle}_test.dart test/views/editor_renewal_test.dart test/services/profile_source_mutation_test.dart test/models/profile_atomic_write_test.dart test/services/providers/provider_readiness_service_test.dart
```
