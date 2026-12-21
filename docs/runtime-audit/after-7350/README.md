# 7350 后续开发记录

[复核后的实施方案](plan.md) · [逐项验收](tasks.csv)

## M0 基线

固定 beta 29a1ecf8、Mihomo 0455d0d。设计沿用 R40、R41b、四个快捷入口和定版首页。六条任务先验证只读解释和失败保护，写入需另验。任务状态以测试对应的代码和证据为准。未采集设备结果。

|用例|7350 自动测试结果|测试入口|
|---|---|---|
|R1–R3|三条期望断言均失败。A 显式值丢失，同名异协议和嵌套列表冲突都返回空集合。|[重放](../../../test/mihomo/runtime_replay_contract_test.dart)|
|R4|旧页面读到本机偏好 7890，合成和确认后为 8190。|[基本配置](../../../test/providers/basic_preview_test.dart)|
|R5–R8|只读数与规则计数两个反例漏报。端口相同和不同两个对照正常。|[运行差异](../../../test/views/runtime_difference_contract_test.dart)|
|历史数据|在加入 R1–R3 的同一轮中，备份、恢复弹窗、作用域、来源和配置用例 157 项通过。含合成归档和旧格式，非真实恢复。|[历史恢复](../../../test/services/backup)、[弹窗](../../../test/views/backup_dialogs_test.dart)|
