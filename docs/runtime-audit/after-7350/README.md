# 7350 后续开发记录

[复核后的实施方案](plan.md) · [逐项验收](tasks.csv)

## 7364 工具页体验包

[改前改后与日夜图](tools64.md) · [复核意见](independent.md) · [动作清单](route-results.tsv) · [构建源码 f1addc17](https://github.com/songzhengpei/Slclash/commit/f1addc17ca393b0d9c3e9f6865633d60c2310163)

- DNS、网络与 VPN、端口、节点、策略组和规则都能从工具首页直接打开。默认只改当前订阅，页面顶部可改成「所有订阅」。技术依据和 YAML 保留在更多设置里。
- 修正测速链接在节点页显示完整地址的问题。清理设备设置、备份、WebDAV 和应用更新等容易误解的说明。
- 全仓 Flutter 2,910 项通过。52 条路径的 150 个动作匹配 224 个不重复用例。使用体验包参数另验 115 项。协议弹窗复验覆盖 58 个分支、1,242 次打开和取消。 未验证手机 VPN、实际安装与多日运行。独立包不支持正式渠道应用内更新。

|文件|SHA-256|
|---|---|
|[ARM64 Profile APK](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7364/SlClash7364.apk)|`887e34467b049d467ca96cd03931679d145c2258dfab675e585aa556bb17c611`|
|[备用 ZIP](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7364/SlClash7364.zip)|`d6d77836aac802c735c847edcddeee15e34ea3d6a85ad4c4fecd6b315564c424`|

版本码 1793167364，包名 `com.slclash.app.qa17.profile`。沿用 7363 的独立 QA17 签名。12 个 ARM64 原生库通过对齐检查。已从[下载分支](https://github.com/songzhengpei/Slclash/tree/fcb47ddcb888400c47e18f7b8c887b2a215977f3)回下载 APK、ZIP 和[摘要](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7364/SHA256.txt)，逐字节比对一致。保留旧版下载。未触发 Beta 或正式版发布。

## 7363 阶段交付

[四种协议改前改后](packet-editor.md) · [剪贴板验证](surfaces.md) · [独立复核](independent.md) · [构建源码 7e758a2b](https://github.com/songzhengpei/Slclash/commit/7e758a2bb232a6108f291d2c1e187dfff91526ae)

- VMess、VLESS、Shadowsocks 和 TUIC 的 UDP 设置集中展示，说明当前选择预计使用哪种方式。修复提供方筛选后仍可能误报不支持版本的问题。
- 全仓 Flutter 2,835 项通过，52 条路径中核对 114 个动作，匹配 164 个不重复用例。按体验包参数复验 86 项。此包为工具页重整之前的版本。

|文件|SHA-256|
|---|---|
|[ARM64 Profile APK](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7363/SlClash7363.apk)|`398cc4041989d27353e85d92daee41872a58f67fbaaa4206c4c6b0d811222b7e`|
|[备用 ZIP](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7363/SlClash7363.zip)|`1e40e6c9cb45c7868780df0a9eca8474c0da7a03de62d92b0e1593711af654d9`|

版本码 1793167363，包名 `com.slclash.app.qa17.profile`。与 7362 的独立 QA17 签名相同，12 个 ARM64 原生库通过对齐检查。已从[下载分支](https://github.com/songzhengpei/Slclash/tree/44da899195fbc722e567eb4067ec9d76161ac4c2)回下载两份文件和[摘要](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7363/SHA256.txt)，逐字节比对一致。旧版下载保留。没有触发 Beta 或正式版发布。

## 7362 阶段交付

[改前改后与验证范围](udp.md) · [独立复核](independent.md) · [构建源码 1929aac2](https://github.com/songzhengpei/Slclash/commit/1929aac2d3284d66cceac71dfe5c8b4d56052b70)

- 修复 VMess XUDP、VLESS XUDP 和 Sudoku 的 UDP 入口端口丢失。使用自定义入口的用户请留意，之前被跳过的 `IN-PORT` 规则可能开始生效。
- 修正 Shadowsocks、TUIC 部分流式封装的上传量偏高。保留历史统计。27 组本机配置完成双向收发与分流复验，Android 真机、长期与渠道验收仍待进行。

|文件|SHA-256|
|---|---|
|[ARM64 Profile APK](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7362/SlClash7362.apk)|`16539a75ec509a4cdfdf6c5fd3a8cc0265694e15977d3afe97fa81ac5d8aa8de`|
|[备用 ZIP](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7362/SlClash7362.zip)|`d909bf0c1316dc573e2061e844f84313f14b22677cbf5de8d0fba79a5492d84e`|

版本码 1793167362，包名 `com.slclash.app.qa17.profile`，与 7361 同一 QA17 证书。已验证 12 个 ARM64 原生库和 ZIP 内的 APK。从[独立下载分支](https://github.com/songzhengpei/Slclash/tree/801d27e28fd0167f6caa6e4a9ded22a2a871a3c4)回下载两份文件与[校验摘要](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7362/SHA256.txt)，均与本地一致。保留旧版，未触发正式版或 Beta 发布。

## 7361 阶段交付

[改前改后与 12 组界面对照](accounts.md) · [动作验证](route-results.tsv) · [独立复查](independent.md) · [逐项状态](tasks.csv) · [构建源码 f69ac701](https://github.com/songzhengpei/Slclash/commit/f69ac7016755e97c0876972efc1795f5369c00b0)

**更新前请留意**　HTTP、SOCKS5、SSH、GOST Relay、TrustTunnel 的旧敏感覆写缺少目标依据时，会暂停重放。请核对来源与目标后重新设置，或恢复跟随。订阅原文和冲突记录保留。

- 节点账号、证书和传输开关集中显示。可粘贴多行证书或私钥，默认遮罩。协议页、单项编辑和 YAML 试算共用认证检查。
- 修复 GOST Relay 切换配置后借用另一份根证书池的问题。仅本机合成服务复现，未观察用户手机。17 个握手和请求场景各复验 5 次。
- 最终全仓 Flutter 2,759 项、Android JVM 342 项通过，未跳过。运行配置和全应用仍在分批验收。[动作表](surfaces.md)列出 52 个路径编号、97 条动作和匹配的 135 个测试。手机系统交接、长期观察及真实渠道升级仍待验。

|文件|SHA-256|
|---|---|
|[ARM64 Profile APK](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7361/SlClash7361.apk)|`fd70f2daf8a39993e8a10264c5cea38f26c7f2568befca2457a81270b4dec4c6`|
|[备用 ZIP](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7361/SlClash7361.zip)|`55bd2d77d7517e18e99de4e614b04edd24725c3bfc02f8923ac5f0a328b8a42e`|

沿用 QA17 独立签名，包名 `com.slclash.app.qa17.profile`，版本码 `1793167361`。已从[独立公开分支](https://github.com/songzhengpei/Slclash/tree/77f7ee608205bab8b326774a64812cacac95adae)回下载 APK、ZIP 和[校验摘要](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7361/SHA256.txt)，与本地产物逐字节一致。旧版保留，未触发正式版或 Beta 发布。

## 7360 阶段交付

[改前改后与 8 组日夜对照](datagram.md) · [构建源码 6795a3ab](https://github.com/songzhengpei/Slclash/commit/6795a3aba4fe3a2b12a65e18a0cb8fd756a4a2ef) · [独立复查](independent.md) · [逐项状态](tasks.csv)

**在旧版为 Hysteria2、Mieru、TUIC 保存过敏感覆写时，请留意升级后的冲突提示。** 缺少身份依据的旧记录会暂停重放。先检查订阅当前目标，再选择重新设置或恢复跟随。

- 端口和认证分组靠前，Hysteria2 切换混淆不混用密码。TUIC 提前检查用户标识和空令牌。Mieru 提示端口互斥。
- 修复同名节点改变实际目标、账号或 TLS 策略后仍沿用旧凭据的风险。已核对 6 条本机转发链路和 4 组撤销、恢复信任的结果。
- 全仓 Flutter 2,685 项通过，3 项已知跳过。手机、长期观察、正式版和 Beta 真实升级等仍未验收。

|文件|SHA-256|
|---|---|
|[ARM64 Profile APK](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7360/SlClash7360.apk)|`feb4cd06e19bda6bee3fffe377d2c67348e5b280cfd7e3eaba9f58830b950521`|
|[备用 ZIP](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7360/SlClash7360.zip)|`b6cfce48056d836be3e2ac9a9ff48e29343629846c413a1c660929940303f70e`|

沿用 QA17 独立签名，包名 `com.slclash.app.qa17.profile`，版本码 `1793167360`。12 个原生库通过 16 KiB 对齐检查。ZIP 内 APK 与直装包一致。APK、ZIP 和[校验摘要](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7360/SHA256.txt)已从公开分支回下载并逐字节核对。[仅含这 3 个文件的分支](https://github.com/songzhengpei/Slclash/tree/08d6a48063f42bd7a5862db0d53514d7eb94c1e9)与旧版分别保留。未触发正式版或 Beta 发布。

## 7359 阶段交付

[切换前后的实际区别与复验](isolation.md) · [构建源码 66bde7a1](https://github.com/songzhengpei/Slclash/commit/66bde7a152f197e72f9dc7993df2b2020a37ea33) · [独立复验](independent.md) · [配置核对表](consumers.md)

**使用自定义 CA 或同一网址搭配多份认证头的用户，建议先升级再刷新。** 合成测试复现旧解析器和提供方的延迟请求可能借用另一份配置的信任。未发现用户手机实际泄露的证据。

- 切换时保留各自的加密 DNS 和提供方信任设置。无法回退时撤销被拒绝的 DNS 和提供方入口。普通暂停保留已接受配置。
- 隔离同名提供方的额度、下载请求标识及条件请求。旧任务关闭后无法再提交响应。
- 显式请求头或自定义 CA 变化后单独存放节点和规则正文。首次使用可能需要重新下载。普通 URL 旧缓存仍可使用，历史来源无法完全追溯。

|文件|SHA-256|
|---|---|
|[ARM64 Profile APK](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7359/SlClash7359.apk)|`b1f27b8d3b0d69d05faff764f50cb239936b22096175ad26a672d3e9e4a6beb5`|
|[备用 ZIP](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7359/SlClash7359.zip)|`2cc06d4d2c5d116a160be1f0e5a35cfba070ad9d2e2b7338538a7ef9ca313f23`|

QA17 独立签名与 7358 相同，包名 `com.slclash.app.qa17.profile`，版本码 `1793167359`。12 个 ARM64 原生库通过 16 KiB 对齐检查。ZIP 内外 APK 相同。APK、ZIP 和[校验文件](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7359/SHA256.txt)已从公开地址回下载并逐字节核对，旧版保留。未触发正式版或 Beta 发布。

Flutter 全仓 2,617 项通过，3 项原有跳过。四种加密 DNS 在本机完成收发。设备、长期运行、渠道升级和整体验收仍未完成。

## 7358 阶段交付

[两组改前与改后对照](transports.md) · [构建源码 2c387387](https://github.com/songzhengpei/Slclash/commit/2c38738710485b50bc4021dc3a687ab77a3647ac) · [入口审查](surfaces.md) · [独立复核](independent.md)

**在旧体验版中编辑过 Shadowsocks 或 Snell 插件凭据的用户，建议先升级。** 旧版在订阅刷新后有机会把覆写带到另一个插件。7358 在缺少身份依据或检测到变化时暂停相关重放。看到冲突提示时，请重新确认节点与插件。问题用合成数据复现，未发现用户手机发生泄露的证据。

- 区分插件、传输和身份认证的适用条件。保留预填内容，切换与取消各自的草稿，补充 XHTTP 和 Snell 版本校验。
- 修复两个 JLS 构造器的自有证书池传递。两批共 24 组本机协议收发测试通过。外部回退握手仍待验证。

|文件|SHA-256|
|---|---|
|[ARM64 Profile APK](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7358/SlClash7358.apk)|`d6b65f075ff8477ba725ced248007be8e59fb0b35974382107c1e961393ef4ae`|
|[备用 ZIP](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7358/SlClash7358.zip)|`4c6369134b5cebf45b9105042bd7499fb2d1205536b29affdbf56841ab7de95f`|

QA17 独立签名与 7357 相同，包名 `com.slclash.app.qa17.profile`，版本码 `1793167358`。12 个 ARM64 原生库通过 16 KiB 对齐检查。隐私标记检查通过。ZIP 内 APK 与直链相同。已回下载 APK、ZIP 和[校验文件](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7358/SHA256.txt)，三者均与本地产物逐字节一致。保留旧下载，没有触发正式版或 Beta 渠道发布。

全仓 Flutter 2,615 项通过，3 项原有跳过。详见[回归范围](transports.md)。任务 20–23 部分验证，24–27 未终验。

## 7357 阶段交付

[前后对比与六张截图](edits.md) · [构建源码 5cd2bcdb](https://github.com/songzhengpei/Slclash/commit/5cd2bcdbe059f9a0b1139d1f5d50e8574dbfb753) · [入口审查](surfaces.md) · [独立复核](independent.md)

- 运行页区分 Android 保活限制、保存值和 QUIC、IP4P 进程开关。回环服务核对资源请求头、条件请求和失败恢复。
- 修复组改名、历史共享规则、开关归属、复杂条件、快速填充和立即返回时可能丢失的编辑。访问控制导入前核对来源与目标。
- 修复换订阅后部分节点错误沿用上一份自定义证书的情况。若使用自定义 CA，建议优先安装本版。已在本机回环服务复现旧问题并确认修复。

|文件|SHA-256|
|---|---|
|[ARM64 Profile APK](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7357/SlClash7357.apk)|`ef5318e65cb65663cd6ffc9662288764f2fa2f5b261d2c9d84a6af81862b43db`|
|[备用 ZIP](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7357/SlClash7357.zip)|`1809749069c0a91ebfc47e6f3deab6970c3a679540dd2d7d737b29d7c2c64f8b`|

沿用 QA17 独立签名，包名 `com.slclash.app.qa17.profile`，版本码 `1793167357`。12 个 ARM64 原生库完成 16 KiB 对齐检查，ZIP 内 APK 与直链相同。已回下载 APK、ZIP 和[校验文件](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7357/SHA256.txt)，三者均与本地产物逐字节一致。历史分支保留。没有触发正式版或 Beta 渠道发布。

全仓 Flutter 2,579 项通过，3 项原有跳过。Go 运行测试和竞争检测通过。详见[回归范围](edits.md)。仍待外部协议、真机网络、渠道升级及第 1、3、7 天观察，不作最终验收。

## 7356 阶段交付

[应用及构建源码 24af3994](https://github.com/songzhengpei/Slclash/commit/24af3994c86394e6c39db2ac1e7549c18fa02963) · [端口对比与八张截图](services.md) · [规则实测](controls.md) · [嗅探实测](consumers.md) · [独立复核](independent.md) · [逐项验收](tasks.csv)

|原来的问题|7356 的变化|
|---|---|
|配置已提交，实际服务不一定占到了端口。|核对旧式服务、顶层转发、控制器和 DNS 双协议。失败拒绝确认，符合条件时恢复上一版。端口 0 保留内部 DNS。|
|控制器密钥更新后，旧长连接可能继续收到数据。|回收旧会话及其升级连接。默认代理入口在接入时固定访问与认证策略。|
|切换解析配置时，旧请求可能查到新 Hosts。|一起发布解析器、服务、映射和 Hosts。后台读写增加竞争回归。|

|文件|SHA-256|
|---|---|
|[ARM64 Profile APK](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7356/SlClash7356.apk)|`aeb454588c5d116a9b93c13cd960c05e3831d6820b3189f86f8554353903340e`|
|[备用 ZIP](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7356/SlClash7356.zip)|`8144effc89fcc922c65d69d1547ac49703090d952013169ae5ea2031b3f1a0b5`|

[校验文件](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7356/SHA256.txt)、APK 和 ZIP 均已从公开直链下载并逐字节比对。包名 com.slclash.app.qa17.profile，版本码 1793167356。QA17 证书与 7354 一致，旧包保留。重新签名后 1,032 个有效载荷条目一致，12 个 ARM64 原生库通过 16 KiB 对齐检查，解压 APK 一致。扫描未发现私密样本和签名私钥。7355 在主机竞争检测发现问题后仅作内部对照，未公开。

**验证范围**　Flutter 全仓通过 2,534 项，3 项既有跳过，分析 95 条提示，无错误或警告。Profile 参数的运行状态页面测试 43 项通过。干净副本首次运行 Go 缺少由 Flutter 生成的合成样本，补齐后通过。加入延迟握手测试后的 Go 四包共 169 个通过事件，含子测试。另有 40 项内核补丁检查、3 项 Android DNS 和 5 项 TUN 主机检查、9 项检查脚本测试、10 项构建工具测试。重放全部 17 个补丁通过。

**附加核对**　应用构建提交之后仅增加测试与记录。4fb6d1eb 验证全部 37 种规则，4ccdf4f4 验证合成 HTTP 和 TLS 嗅探。加入嗅探后运行切换测试通过 3 轮竞争检测，访问、解析、控制器专项各 5 轮。未验证手机 VPN 实际接管、跨用户、换网、长期运行、真实渠道升级和全部应用交互。没有触发正式版或 Beta 发布。

## 7354 阶段交付

[业务源码 8da75c9f](https://github.com/songzhengpei/Slclash/commit/8da75c9fd1c8d946cc8ddb2c7aad126284054563) · [前后对比与四张样图](dns-clock.md) · [独立复核](independent.md) · [进度表](tasks.csv)

|问题|变化|
|---|---|
|Fake-IP 切换地址池后可能继续分配旧地址|内存与磁盘均核对地址范围。保留老版缓存，新版首次重新分配。运行配置中分别标出两个地址族的存储和启用情况。|
|迟到的 NTP 响应清空新订阅的时钟偏移|按服务实例核对并绑定应用会话。暂停或关闭时撤销。区分正在等待、收到响应和系统写入失败。|
|地理数据库更新周期容易混淆|在内核字段说明 Android 实际使用资源页的检查计划。|

|内容|SHA-256|
|---|---|
|[ARM64 Profile APK](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7354/SlClash7354.apk)|`ee293202e77d4fdb9bf1275db1782ff804b272cff8afa21f8360a21588cbe67b`|
|[备用 ZIP](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7354/SlClash7354.zip)|`137adca56f3e39f83d2930b03be0da4329a22daf9634565297b9d099f669c654`|

[校验文件](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7354/SHA256.txt)与两份下载逐字节回查通过。包名 com.slclash.app.qa17.profile，版本码 1793167354，QA17 签名一致，旧包保留。核验 1,032 个有效载荷条目、12 个 ARM64 原生库、16 KiB 对齐及解包一致性。扫描未发现私密样本及签名私钥，确认存在地址池和校时标记。

全仓首轮一处旧标签查找失败，更新测试后在隔离构建副本重新运行，Flutter 2,528 项通过，3 项既有跳过同 7353。Profile 参数专项 78 项通过。分析 95 条提示，无错误或警告。Go 四包 168 个通过事件含子测试，34 项补丁检查及 3 项 CMFA、5 项 TUN 主机检查通过。Fake-IP 和 NTP 依赖包各通过 5 轮竞争检测。未触发正式或 Beta 发布。

**使用限制**　7354 的旧式 Shadowsocks、VMess、顶层转发及本地控制器在端口已被占用时可能误报成功。旧式 Shadowsocks 的 TCP 绑定失败还可能残留 UDP 端口。这些是构建期间用回环服务新复现的问题，属于第 22 项。不得将本包作为端口冲突已修复或手机系统验收的证据。

## 7353 阶段交付

[应用源码 14cca559](https://github.com/songzhengpei/Slclash/commit/14cca55906edcdae27d92059c6b8395dcffce803) · [独立复核](independent.md) · [逐项进度](tasks.csv)

|原来|本轮改动和验证|
|---|---|
|规则集即使为空，也只能看到已声明的规则|在预计出站和各提供方明细中显示内核报告的数量。运行版本不符或有未应用的草稿时不挪用旧值。[四主题对照](providers.md)|
|更新规则集时，读取计数和请求匹配可能与更新并发读写|在固定内核复现，增加一处原子快照补丁，读操作各自使用同一份策略。已复跑并发检测。[复核记录](independent.md)|
|浏览器导入链接可能进入日志和确认框，旧版预览失败可能显示原始错误|改用 Android 内存传递，确认显示来源网站。若地址变化，重新请求确认。统一预览重试。无法撤回旧日志。[弹窗和入口](surfaces.md)|
|更新逻辑缺少线上旧记录与现有发布模板的联合验证|用公开历史记录和两套模板离线验证，覆盖同通道和手动切换。[更新测试](surfaces.md)|

|下载内容|SHA-256|
|---|---|
|[ARM64 Profile APK](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7353/SlClash7353.apk)|`8b8532a9dd5a1c134190ffe3d0dad6f34f45f8fd85e8d85562504ecfb9a941d8`|
|[ZIP 内含相同 APK](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7353/SlClash7353.zip)|`bd13defa7343d7f5d7537553da0646d749398ce954da8259d8e2972036bdbc01`|

[校验文件](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7353/SHA256.txt)、APK 和 ZIP 已从公开地址下载并逐字节核对。旧版保留。包名 com.slclash.app.qa17.profile，versionCode 1793167353，签名沿用 QA17。验证 1,032 个签名以外的条目、12 个 ARM64 原生库、16 KiB 对齐及 ZIP 解包。核对新接收器和提供方代码已入包，旧插件日志标记不在包中。扫描未检出私密样本和签名私钥。

Flutter 全仓 2511 项通过，3 项原有跳过分别为主机 QuickJS 不可用、RawConfig 未知顶层键、RawDNS 与 RawTun 未知同级键。静态检查 95 条提示，无错误或警告。Android JVM 共 342 项通过，其中 app 43、service 254、common 45。Go 固定补丁副本四个包共 168 个通过事件，含子测试。未触发正式版或 Beta 发布。实机安装、系统交接、网络切换与长期运行仍待验证。

## 7352 阶段交付

[应用源码 e2780722](https://github.com/songzhengpei/Slclash/commit/e2780722023e128f048386591c408a0b6fd77a7e) · [本轮独立复核](independent.md) · [逐项进度](tasks.csv)

|原来|本轮改动和验证|
|---|---|
|部分通用开关跨订阅残留|切换时重新核对地理数据模式，恢复 QUIC 标志与系统 hosts 行为。[切换和 DNS 验证](listeners.md)|
|独立端口失败可能仍提示成功，暂停恢复后转发丢失|按监听实例回读。失败释放占用，重启上一个已确认配置。明确区分继承全局账号与关闭账号认证。[四主题截图](listeners.md)|
|同名参数套用其他协议初值，别名触发错误提示|按 52 个解码分支整理 1,851 项声明，核实 25 个非零解码初值。区分缺省、兼容键和运行限制。[控件与样张](controls.md) · [逐协议表](branches.tsv)|
|提供方刷新后实际去向缺少证据|通过受控直连目标和两个 CONNECT 服务核对更新与回落。发现远程规则集可能为空，当前包仍只显示声明。[本地请求实验](outbound.md)|

|下载内容|SHA-256|
|---|---|
|[ARM64 Profile APK](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7352/SlClash7352.apk)|`b476d93bf6692bf1e81bef63086112e2fc70fd3fc89e909f77268e759e8bd5b2`|
|[ZIP 内含相同 APK](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7352/SlClash7352.zip)|`ee7f59bc31c5c30f1c3ebb9cbef33f48787e46daa4fce8508ad8326896ddb298`|

[校验文件](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7352/SHA256.txt)、APK、ZIP 均从公开直链下载并逐字节核对。保留旧版，未触发正式或 Beta 发布。包名 com.slclash.app.qa17.profile，versionCode 1793167352，签名与 7351 一致。校验 1,033 个签名之外的文件、12 个 ARM64 原生库、16 KiB 对齐及 ZIP 解包一致性，未检出私密样本地址、临时路径、测试标记或私钥材料。

最终业务源码 Flutter 全仓 2485 项通过，3 项原有跳过。Dart 静态检查 95 条提示，无警告或错误。固定内核补丁副本运行 Go 包装层、配置夹具、提供方与 TUN 共 166 个通过事件，含子测试。另加的回环路由实验连续运行 10 次。没有用这些结果推断手机上的权限、真实网络、性能和长期稳定性。Android JVM 数据沿用下方 7351 记录。

## 7351 阶段交付

[改前改后与界面截图](changes.md) · [三轮独立复核](independent.md) · [控件与协议](controls.md) · [1,261 条来源与消费者](consumers.md) · [工具与弹层](tools.md)

本轮以 7350 的 beta 代码为起点。应用源码 [87be0fb1](https://github.com/songzhengpei/Slclash/commit/87be0fb19fe43a5fcc7b7f9c44e4aecb84ef5d24)。只推送 beta 与独立下载分支，未触发正式版或 Beta 发布。M2 已交付体验包，M3 和 M4 的剩余项目见施工单，尤其是手机、真实安装与长期数据。

|下载内容|SHA-256|
|---|---|
|[ARM64 Profile APK](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7351/SlClash7351.apk)|`1041a5ef188cae6a218fa7954f16e0a4093078b327172ebe21ff15f4e307d82f`|
|[ZIP 内含相同 APK](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7351/SlClash7351.zip)|`df3a5f1645c18ca243c718fbda722dbced8a2a6446b07c32f7cf2888c5fc0464`|

[公开校验文件](https://raw.githubusercontent.com/songzhengpei/Slclash/qa17-download-7351/SHA256.txt)与两个包均已匿名下载并逐字节比对。旧包保留。包名 com.slclash.app.qa17.profile，versionCode 1793167351，沿用 QA17 的内部 versionName 9.9.10。签名证书 SHA-256 为 `9308100b4e20e3ecdc9f22cd4a46d644316316e77b9138db649ac89098c92327`，与 7350 核对一致。核实 12 个 ARM64 原生库、16 KiB 对齐、签名与 ZIP 内容。检查包内未发现授权样本地址、测试临时目录、密钥文件或 PEM 私钥。Apache Tika 的固定文件类型识别文本与 7350 一致。未安装到手机。

## 交付验证

|步骤|结果与边界|
|---|---|
|Flutter 3.44.1|最终业务源码运行 `flutter test --no-pub --concurrency=3 -r expanded`，2,426 项通过，3 项原有跳过。后添加的大样本单独运行，未叠加进全仓计数。Profile 参数另跑实际试算控件及注入试算数据的 17 项与工具搜索、端口等 28 项。|
|静态检查|`dart analyze lib test` 未发现错误和警告，保留 95 条提示。字段生成结果和消费者索引在实际打包用的补丁副本上复查。|
|Go|独立补丁副本中包装层 115、兼容性夹具 30、提供方 13、TUN 6，共 164 个通过事件，含子测试。第一轮未建立 Flutter 夹具路径，补齐后重新运行。|
|Android JVM|app 41、service 254、common 45，共 340 项，无失败或跳过。没有以单元测试推断真机授权或网络已经验证。|
|离线样本|三份授权样本均通过源解析与引用检查，合成结果对比覆盖 712、150、200 条路径，未检出 YAML 差异。输入和输出检查在禁用网络调用的独立进程中执行，Flutter 在本地进行合成与覆写回退。未实例化原始节点，未执行私人脚本，实际应用内核只用白名单标量、直连测试规则和关闭监听的净化配置。三个净化用例均拒绝无效规则和协议。测试结束删除本轮私密副本。|
|大配置|[合成压力样本](../../../test/mihomo/runtime_large_profile_test.dart)含 500 节点、10,000 规则、1,335,969 字节。编辑最后一行后，其他节点、规则和源字节保持不变，覆写记录小于 500 字符。两次宿主机 JIT 草稿及投影分别用时 137 ms 与 59 ms。该读数不能代表手机首屏、峰值内存、P95 和帧率。|

[脚本阶段及规范化测试](../../../test/mihomo/runtime_config_regression_test.dart)保留三个已有跳过。宿主 Flutter 测试缺少 QuickJS 原生桥，另两项直接测试 RawConfig 原本会丢失的未知顶层键、DNS 与 TUN 同级键。实际应用会合并原文，另有保全测试。未将跳过项当作通过。

在独立副本重新执行依赖锁定和 build_runner 生成，一共五个 Riverpod 调试源码哈希变化。已在 fe376a5b 同步并逐文件比对 lib，旧哈希字符串不在 7351 的 libapp.so。重新运行 81 项相关回归通过。其余提交只涉及文档、测试与核查工具。安装包使用 87be0fb1 的应用源码。

## 使用与回退

1. 先开[运行配置](readings.md)，看当前订阅、上次提交及读数是否匹配。离线预览不验证端口占用或联网效果。
2. 保存前按订阅核对影响。密钥等限定到明确选择的来源。来源身份变化后不自动沿用，旧版证据不足时进入冲突检查。受限密码和普通 UDP 可以共存。共享端点与密码不兼容时阻止保存。
3. 在原作用域恢复跟随，先确认预计变化再提交。旧版未绑定的具名记录不自动猜测身份。改写非敏感旧记录时保留受修订约束的只读旧副本，显式清除优先。旧版本客户端不认识分区与身份保护，避免用降级代替撤销。
4. 切后台、超时、智能暂停或换源后等待读数重新核实。服务未确认或仅部分应用时，不据此判断代理已连通。恢复失败时检查当前偏好和设备会话，之后可重新应用当前设置。

[仪表盘](dashboard.md) · [订阅与代理](profiles.md) · [出站](outbound.md) · [端口及 DNS](ports-dns.md) · [Android 网络](android.md) · [设计复核](design-review.md)

## M0 基线

固定 beta 29a1ecf8、Mihomo 0455d0d。设计沿用 R40、R41b、四个快捷入口和定版首页。六条任务先验证只读解释和失败保护，写入需另验。任务状态以测试对应的代码和证据为准。未采集设备结果。

|用例|7350 自动测试结果|测试入口|
|---|---|---|
|R1–R3|三条期望断言均失败。A 显式值丢失，同名异协议和嵌套列表冲突都返回空集合。|[重放](../../../test/mihomo/runtime_replay_contract_test.dart)|
|R4|旧页面读到本机偏好 7890，合成和确认后为 8190。|[基本配置](../../../test/providers/basic_preview_test.dart)|
|R5–R8|只读数与规则计数两个反例漏报。端口相同和不同两个对照正常。|[运行差异](../../../test/views/runtime_difference_contract_test.dart)|
|历史数据|在加入 R1–R3 的同一轮中，备份、恢复弹窗、作用域、来源和配置用例 157 项通过。含合成归档和旧格式，非真实恢复。|[历史恢复](../../../test/services/backup)、[弹窗](../../../test/views/backup_dialogs_test.dart)|

## 具名重放首轮

修复 R1–R3。按唯一名称保留同值选择和单项恢复，递归冲突返回到具体行，记录版本、类型和需要时的端点指纹。旧版没有类型依据时保留原编辑并要求复核。全局无范围敏感编辑不直接传播。没有把旧存储一次性转换成新意图。仅对新编辑写入扩展元数据。旧版代码不能识别新增保护条件，禁止带新编辑直接回退到 7350。

重放、文档、独立复审反例、来源和作用域五组 33 项通过。另测新编辑重排、序列化重开、同时固定两行后恢复其中一行、旧格式暂停和敏感端点变化。静态分析本次三份配置源文件和测试无问题。大规模多源迁移、界面确认、存储故障和实机待后续核对。

## 预览、预检与临时介质

旧版规范化与预检在磁盘建立短期明文副本。现以 48 KiB 原始字节分块送入 Go，使用独立随机票据，按偏移有序接收，读取一次即移除。客户端异常时尽力撤销，服务进程终止时随内存释放，空闲 30 秒回收未读数据。最多同时 8 个上传、合计预留 64 MiB，超额拒绝，禁止回退到临时明文。原始订阅与运行配置的必要持久化另计，不承诺内存立即擦除。没有删除用户原件、缓存或旧设备上的文件。

[分块用例](../../../test/core/runtime_buffer_test.dart)与控制器、原文和脚本保全共 83 项通过。[Go 独立测试](../../../core/runtime_buffer_test.go)验证并发分离、乱序/重复、容量、一次性、未完成、取消和超时回收，以及规范化和两种校验。既有 Binder 返回路径沿用分块。Android 实际服务异常、极端内存和恢复另验。
