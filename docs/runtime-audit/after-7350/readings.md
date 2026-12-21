# 运行配置与差异复核

## 复现依据

旧版参照为 beta `29a1ecf8`，应用代码为 `21122ee3`。断言随 `611830d5` 的 `test/views/runtime_difference_contract_test.dart` 固定。样例沿用 `exampleRuntime()`，配置中的混合端口为 7892，规则为一条 `MATCH,DIRECT`，未提供 `tcp-concurrent`。以下为 Flutter 组件测试，回包由测试传入。

| 用例名 | 单独输入 | 7350 | 新判据 |
| --- | --- | --- | --- |
| R5 live value without submission | 仅有并发连接回读为真 | 查不到该项 | 1 项，缺少可比基准，不能判作运行偏差 |
| R6 rule count is evidence about quantity only | 解析计数 2 | 查不到该项 | 1 项，配置 1 条、解析 2 条，内容和是否被使用仍待核实 |
| R7 mixed port mismatch | 回读 7999 | 1 项 | 1 项，提交与运行不同 |
| R8 matching mixed port | 回读 7892 | 0 项 | 0 项，只说明该可比标量一致 |

在应用代码改动前单跑上述四条，R5、R6 均未找到预期的「运行差异 · 1」，R7、R8 通过。实施后四条通过。

## 如何复查

在仓库根目录使用 Flutter 3.44.1 运行以下命令。

```sh
flutter test --no-pub --dart-define-from-file=tool/ui_profile.json -r expanded -j 2 \
  test/views/runtime_difference_contract_test.dart \
  test/views/runtime_view_test.dart test/views/runtime_controls_test.dart \
  test/mihomo/runtime_review_test.dart test/mihomo/runtime_evidence_test.dart \
  test/views/runtime_readings_test.dart
```

单独生成合成样张时，使用真实字体并指定输出目录。测试使用项目静态色板，模拟 384 dp 默认字体、320 dp 1.3 倍字体，分别覆盖灰黑和蓝白的明暗两档。图片为 Flutter 组件渲染，未启动 VPN，也未加载外部订阅。

```sh
flutter test --no-pub --dart-define-from-file=tool/ui_profile.json \
  --dart-define=dart.vm.profile=true --dart-define=READINGS_FONT=/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc \
  --dart-define=READINGS_SHOTS=/tmp/runtime-readings \
  test/views/runtime_readings_test.dart
```

## 核对口径与剩余风险

- 运行读数只在已确认的作用域、版本和会话内对照其提交值。版本变化时单列上一版提交、当前预计和未保存的草稿。合成输入中上一版提交和回读均为 7999，当前预计 7892，草稿 8411，不能把它们报作运行偏差。没有确认记录时，生产读取不传入运行读数。测试直接注入的孤立回包仅用于复现边界。
- 差异页按路径分组。冲突和运行偏差优先，解析、计数、缺少基准、版本、草稿、配置变化随后列出。同一路径首项分类下显示其他相关说明。相同计数和缺少回读另列，不计入差异总数。规则仍按顺序核对。具名列表按唯一名称核对，重名时不合并。固定时长沿用内核接口原单位。
- 运行页首行展示采样时刻。离开前台、切换来源或会话变化会撤下运行依据。30 秒是本页选择的重新核对间隔。前台可见且有匹配记录时只重新读取证据，已打开的详情保留输入并标为过期。切后台、停机、重绑、迟到响应与驻留使用模拟状态覆盖部分路径，手机实测仍待补充。
- 端口详情区分配置预留与内核回读，独立监听仅按配置提示地址范围和认证风险，未验证实际绑定、外部可达性和系统占用。DNS 的解析值不能证明某次查询结果。Android VPN 建立参数与系统观测分列，测试中的 1400、9000 和系统代理跳过原因均来自合成样例。
- YAML 草稿仍需私密确认。订阅源值以解析后重新编码的形式展示，无法还原注释与排版。源值不可用时整份 YAML 仅供查看。固定、恢复跟随和显式移除均先写草稿，页面关闭前可以撤销。
- 本轮视图和比较逻辑没有新增存储格式。回退时一并恢复 `runtime_view.dart`、`runtime_fields.dart`、`runtime_evidence.dart` 及相关页面入口，保留已保存数据及其兼容读取。不要用回退界面覆盖用户覆写。
