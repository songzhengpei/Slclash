# Android 接管读数

任务 08、17、18 的 Android 部分。以下数据来自合成测试。设备授权、真实 VPN 接口、系统代理和出站均待验证。

## 入口与读数

- 运行配置 → Android VPN。配置块取当前预览。例中 `tun.mtu` 为 1400，手机的接口计划为 9000。修改配置块不改变 Android Builder 或 Go 接管参数。
- 工具 → 网络 → 核对 VPN。网络设置供订阅共用。手动核对只读原生状态，前后两次读数需一致。没有匹配的运行提交也能单独查设备。点「查看应用范围」才进入应用清单。排除域名继续不预览、不计数。
- 服务参数表示请求和计划。已建立的接口可能早于最新请求。每次成功建立都有独立序号，回执取自当时的 [VpnService](../../../android/service/src/main/java/com/follow/clash/service/VpnService.kt) 和内核接管结果。接口建立失败、内核未接管或系统撤销不会产生可用的成功回执。
- [回执](../../../android/service/src/main/java/com/follow/clash/service/VpnReceipt.kt) 仅驻留在当前绑定的服务对象中。读取要求当前会话仍在运行，服务可用，会话号和启动时间匹配。Flutter 再核对服务代次、修订、监听失败修订和完整的脱敏附件。写入授权的判定保持原样。网络页在进入后台、切换订阅、暂停、设置变化、从应用清单返回或经过 30 秒时撤下读数。核对期间不轮询。
- Android 10 以下、检测到关联用户、无法核实关联用户、未请求、已附加五种分支单列。只有本次成功建立才显示实际分支。准备阶段未获得 VPN 授权时，仅在上次启动仍有效且服务已停止时提示。没有远端回包时显示未知。
- 应用范围按 Builder 规则调用统计成功和跳过，允许列表包含客户端自身，排除列表移除自身。计数不代表去重后的应用数量或实际流量。路由和 DNS 只给数量，地址族取 VPN 接口。回执不包含地址、网段、用户身份、包名、排除域名或原始错误文本。接口参数来自建立时传入的值，尚无绑定到本次接口的独立系统测量。每个应用是否采用代理、某次请求的出口、DNS 查询结果仍须分别验证。

## 自动验证

|范围|操作与判据|
|---|---|
|[服务 JVM](../../../android/service/src/test/java/com/follow/clash/service/VpnReceiptTest.kt)|合成 API 28、29 和 34 的系统代理分支。模拟无效包、允许及排除规则、关闭应用控制。缺少有效文件描述符、接管失败、暂停、结束、重建及旧回包不能复用成功结果。含 IPv6、路由、DNS、MTU 和隐私哨兵。|
|[应用 JVM](../../../android/app/src/test/kotlin/com/follow/clash/VpnPermissionReceiptTest.kt)|未获授权只为已停止的会话附上失败提示。运行中、暂停、过渡态或无回包不追加。|
|[Flutter](../../../test/views/network_evidence_test.dart)|模拟原生通道，从网络页核对、打开应用范围并返回。检查两次只读请求和一次应用清单读取，不写入设置。验证授权、超时、后台、重试、状态变化、无回执、仅代理、接口计划与建立结果。保留 [R41b 回归](../../../test/views/network_settings_test.dart)。|

在 Android 目录运行 Gradle 8.13，使用 `--offline -Ptarget-platform=android-arm64 :service:testDebugUnitTest :app:testDebugUnitTest -x :app:compileFlutterBuildDebug`。服务 254 项、应用 41 项均通过，无跳过或失败。跳过 Flutter 构建，JVM 测试不打包 APK。已有 Gradle、Kotlin 和插件迁移提示仍在。

在仓库根运行 `flutter test --no-pub test/views/network_settings_test.dart test/views/network_evidence_test.dart`，27 项通过。另用 `--dart-define-from-file=tool/ui_profile.json --dart-define=dart.vm.profile=true --dart-define=APP_ENV=qa17` 运行回执专项，19 项通过。定向 Dart 静态检查通过。蓝白与灰黑各明暗两档，320 和 384 dp。临时样张使用 Noto Sans CJK SC、SlIcon、合成服务和真实组件，320 dp 为 1.35 倍字号，384 dp 为 1 倍。样张覆盖网络页、展开回执和配置块对照，不能作为 Android 实机结果。

## 设备复验

在受控网络上分别拒绝和授予权限，核对旧会话回包、同会话更换接口、智能暂停恢复、系统撤销、进程重建、换网和只开代理。在 Android 10 以下与更新系统上核对代理，在有无关联用户的设备上分开检查。使用测试应用和受控端点核对规则、IPv6、DNS 与出口。不要在共享截图展示用户地址、域名和应用清单。
