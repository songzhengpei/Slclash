# 开发与发布

## 环境

从仓库根目录操作。首次使用时初始化 Mihomo 子模块。

```powershell
git submodule update --init --recursive
```

版本以 [Android 版本目录](../android/gradle/libs.versions.toml)和 [Beta 工作流](../.github/workflows/slclash-android-beta.yml)为准。当前 CI 使用 Flutter 3.44.1、JDK 21、Go 1.24.0 和 Android NDK r28c。将 Flutter、Go、Python 3、Android SDK 的 platform-tools 加入 PATH，设置 `ANDROID_HOME` 指向本机 SDK。Windows 构建入口优先使用 `FLUTTER_ROOT` 下的 Dart，其次在 PATH 中查找 Flutter 或独立 Dart SDK。Bash 检查可使用 Git Bash。

```powershell
$env:ANDROID_NDK = Join-Path $env:ANDROID_HOME 'ndk/28.2.13676358'
flutter doctor -v
go version
java -version
adb devices
```

可选的项目缓存放在已忽略的 `.dev-tools/`。已有缓存可继续使用，以下设置仅作用于当前 PowerShell 会话。

```powershell
$cache = Join-Path (Get-Location).Path '.dev-tools'
$env:GRADLE_USER_HOME = Join-Path $cache 'gradle'
$env:GOPATH = Join-Path $cache 'go-pkg'
$env:GOMODCACHE = Join-Path $env:GOPATH 'mod'
$env:GOCACHE = Join-Path $cache 'go-cache'
$env:PUB_CACHE = Join-Path $cache 'pub-cache'
```

## 构建与安装

本地实机验证统一构建 **Profile APK** 并覆盖安装，**不打 Debug APK**：

```powershell
flutter pub get
$buildNumber = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
flutter build apk --profile --target-platform android-arm64 --build-number=$buildNumber
adb install -r build/app/outputs/flutter-apk/app-profile.apk
```

Gradle 在 CMake 和 native library 合并前调用 Go 构建工具。单独调试 Go 构建时，在根目录执行 `plugins\setup\buildkit\run_build_tool.cmd android --arch arm64`，Linux CI 使用对应的 [shell 启动脚本](../plugins/setup/buildkit/run_build_tool.sh)。构建工具把 `libclash.so` 和 C 头文件输出到 `libclash/android/`，并复制到 `android/core/src/main/` 对应的 `jniLibs` 和 `cpp/includes` 目录。构建会应用 [Mihomo 补丁](../core/patches/mihomo/README.md)。

默认 debug 包为 `com.slclash.app.dev`，profile 包为 `com.slclash.app.profile`，正式签名包为 `com.slclash.app`。本地没有配置正式签名时，release 构建也使用 `.dev` 后缀。常用包名和签名分支由 [应用 Gradle 配置](../android/app/build.gradle.kts) 定义。

Debug、Profile、Beta 和正式版共用定版界面。本地真机调试与实机验收统一用 `flutter build apk --profile --target-platform android-arm64 --build-number=<高于已装版本码>` 构建 Profile 包（`com.slclash.app.profile`）并执行 `adb install -r` 覆盖安装，不构建 Debug 包；覆盖前核对包名、签名和 VPN 状态。记录源码提交、构建参数与 APK 摘要，按[界面规范](ui-guidelines.md#实机评审)验收。

首装验证可追加 `--android-project-arg=slclashIsolatedProfile=true`，确认包名后缀 `.qa17.profile`。不清空日常数据，验证后只移除本轮创建的隔离包。[运行体检](beta-diagnostics.md)仅向标准 Profile 和满足包名、签名与渠道条件的 Beta 开放。调试签名的本地 release 不能验证正式覆盖安装。

## 脚本与维护工具

| 用途 | 入口与调用方 |
| --- | --- |
| 日常检查 | [仓库检查](../scripts/check_repo_health.py)验证文档地图、补丁和退役入口。[兼容性工作流](../.github/workflows/mihomo-compatibility.yml)在 PR 上运行。 |
| 内核升级 | [更新工作流](../.github/workflows/mihomo-core-update.yml)使用版本关系检查、回归、变更摘要与草稿 PR 脚本。[补丁说明](../core/patches/mihomo/README.md)列出加载顺序。 |
| 发布 | [正式版工作流](../.github/workflows/slclash-android-release.yml)调用来源锁定、备份清单、回归、[更新日志](../tool/add_release_changelog.dart)和 APK 校验。发布与更新脚本可能写入远端。 |
| 启动图标 | [生成器](../tool/generate_launcher_icons.cjs)从 `assets/images/icon/launcher_*.svg` 生成 Android 资源。修改图标时按文件首行运行，复查产物差异。 |
| 设备诊断 | [性能采集](../tools/perf/README.md)与 [MCP 伴生桥](mcp.md#开发者-adb-伴生桥)分别面向性能复测和开发排障。 |

## 检查

以下命令使用 Python 3。若本机命令为 `python3`，对应替换 `python`。日常快速检查与按需 Flutter 检查已收拢为统一入口：

```powershell
# 快速仓库健康、脚本单测与契约检查（~2s）
python -B scripts/verify_local.py

# 改动 Dart 代码时按需追加静态分析与定向单测
python -B scripts/verify_local.py --analyze --test test/views/profiles/media_check_test.dart
```

如需单独分步执行或做全量 Flutter 集成验证，也可直接运行：

```powershell
python -B scripts/check_repo_health.py
python -B -m unittest discover -s scripts -p 'test_*.py'
python -B -m unittest discover -s tool -p 'test_slclash_adb_mcp.py'
python -B -m unittest tools/perf/tests/test_harness.py
bash scripts/test_mihomo_core_relationship_contract.sh
flutter analyze
flutter test test/views/profiles/media_check_test.dart
flutter test test/build_channel_contract_test.dart test/services/diagnostics/beta_diagnostics_test.dart
```

- 改动生成模型、Provider 或数据库 schema 时，先执行 `flutter pub get`，再执行 `dart run build_runner build --delete-conflicting-outputs`，最后执行 `flutter analyze`。
- 首次构建 ARM64 APK 后，在 `android/` 运行 `.\gradlew.bat :app:testDebugUnitTest :service:testDebugUnitTest :common:testDebugUnitTest`。Bash 用 `bash gradlew` 替换 `.\gradlew.bat`。
- [构建工具](../plugins/setup/buildkit/build_tool/)独立解析依赖，在该目录运行 `dart pub get --enforce-lockfile` 和 `dart test`。
- 改动 Go 依赖时，在 `core/` 运行 `go mod tidy`。配置回归用本轮 Flutter 测试生成运行 YAML，确认构建已应用对应补丁，再执行 Go 检查。

```powershell
flutter test test/mihomo/runtime_config_regression_test.dart test/mihomo/runtime_config_ownership_test.dart test/mihomo/e2e_compatibility_test.dart
go -C core test -count=1 ./configfixture ./providerbridge
go -C core/Clash.Meta test ./tunnel/statistic
```

内核升级 CI 的完整检查顺序见 [validate_mihomo_core.sh](../scripts/validate_mihomo_core.sh)。Android 发布前与稳定性分支回归见 [Android Stability Gate](../.github/workflows/android-stability-gate.yml)：依次执行仓库健康检查、[Mihomo 与 Go 全量回归（含 `./tun`）](../scripts/mihomo_regression.sh)、`arm64` 生产内核编译校验、`flutter analyze`、Android Gradle JVM 单测（`:app`/`:common`/`:service`），以及基于硬件 KVM Android 14 模拟器的[端到端冒烟回归](../scripts/android_emulator_smoke.sh)（覆盖冷启/启停/切页/热更新 `systemProxy`/`hidden` 保活/`keepVpnOnTaskRemoved` 任务移除与进程被杀重开恢复，以及崩溃/ANR/FGS/非零 `EXIT_SELF` 硬门禁）。

升级 Mihomo 时，用[补丁行为测试](../scripts/check_mihomo_patch_contracts.py)复核下载跳转。移除 `https-redirect-guard.patch` 前，先在未应用该补丁的上游版本验证合法 HTTPS 跳转、拒绝降级和跨源凭据隔离，再同步调整补丁清单与测试登记。

### Android 16 KB 页兼容检查

QuickJS 使用[仓库内的原生依赖与版本替换规则](../third_party/README.md)。升级 Flutter、NDK、插件或预编译库后，用实际交付的 arm64 APK 检查。以下命令在仓库根目录执行，按实际产物替换路径。

```powershell
python -B scripts/test_verify_release_apk.py
$apk = 'build/app/outputs/flutter-apk/app-arm64-v8a-release.apk'
python -B -c "import sys; sys.path.insert(0, 'scripts'); from verify_release_apk import packaged_digest; print(packaged_digest(sys.argv[1]))" $apk
& "$env:ANDROID_HOME/build-tools/36.0.0/zipalign.exe" -c -P 16 4 $apk
```

Beta 和正式版工作流共用 [APK 检查](../scripts/verify_release_apk.py)。本地也可用上面的命令复查 Profile 包。每个 arm64 动态库的 ELF 加载段都须满足至少 16 KB 的对齐要求和地址偏移同余。未压缩库还须检查 ZIP 数据起点。压缩库解包后仍须满足 ELF 要求。验包同时核对必需库，包含 QuickJS。

在 4 KB 和 16 KB Android 环境分别运行 `adb -s <设备> shell getconf PAGE_SIZE`，应分别得到 4096 和 16384。检查首次冷启，再通过实际脚本入口验证返回配置、中文嵌套数据、异常传递和错误后再次执行。使用转译环境时另核实包的 `primaryCpuAbi` 及进程读到的页大小。详见 [Android 页大小指南](https://developer.android.com/guide/practices/page-sizes)。

## 发布

中英文 README 的正文由 `main` 维护。`beta` 更新[预览图](ui-guidelines.md#readme-预览图)，仅涉及图片、替代文字和对应图注。分支维护说明放在 `docs/`。合并前运行 `git diff origin/main beta -- README.md README_EN.md docs/images/readme`，合并后再对照合并前的 `main` 核对结果，保留预览区以外的原文。

- Beta 从 `beta` 手动触发，标签为 `YYYY.MM.DD-beta`，产出 GitHub prerelease。工作流按 Go 源码、子模块提交和工具链缓存原生构建产物。
- 正式版先将 `beta` 合入 `main` 并推送，再推送 `vX.Y.Z` 或 `X.Y.Z` 标签。也可以从 `main` 手动触发正式版工作流。正式版重新编译 Go 内核。
- [Mihomo 更新工作流](../.github/workflows/mihomo-core-update.yml) 检查官方稳定版并维护面向 `beta` 的草稿 PR。参见[升级、产品评估和补丁退役](mihomo-upgrade.md)。合入前检查该提交的兼容性、Android 构建结果和产品影响。

```powershell
gh workflow run slclash-android-beta.yml --ref beta -f tag="YYYY.MM.DD-beta"
gh workflow run slclash-android-release.yml --ref main -f tag="vX.Y.Z"
```

### Beta 覆盖安装核验

Beta 使用 Flutter 3.44.1 和 `--dart-define=APP_ENV=beta` 构建 arm64-v8a release 包，包名为 `com.slclash.app`，版本名固定为 `9.9.9`。独立的 Profile 和调试包不参与应用内更新。

两条发布工作流在 APK 验证后将成品清单中的 `Android versionCode: 数字` 单独写入发布说明。分 ABI 构建会调整版本码，不能用构建参数或发布时间代替。正式版只检查版本号更高的正式版，兼容旧正式版未标注版本码的发布说明。Beta 分别选出版本码严格高于本机的最新正式版和 Beta，缺少版本码时跳过。两个渠道均可更新时默认选版本码较高的一项。安装正式版后切回正式版更新规则。

[应用内更新](../lib/common/update.dart)从 GitHub 官方 API 或官方发布页取得附件摘要。下载先尝试加速线路，再尝试官方附件地址和可用的官方资产 API。镜像不能决定版本或校验值。[安装前](../android/app/src/main/kotlin/com/follow/clash/plugins/UpdateApk.kt)复核签名、包名、版本名、版本码、架构和摘要，最终由 Android 系统安装器确认。

需要从指定正式版升级时，用 `adb shell pm path com.slclash.app` 定位已安装的 base.apk，拉取后用 `apksigner verify --print-certs` 和 `aapt2 dump badging` 读取签名证书 SHA-256 与版本码。将两者分别作为 `-f expected_cert_sha256=...` 和 `-f installed_version_code=...` 追加到上面的 Beta 命令。CI 要求签名匹配且新版本码更高，检查通过并上传构建产物后才创建新标签。已存在的标签不会被改写。发布后下载附件，复核签名、包名、版本码与架构。

### 正式版核验与重试

正式版使用 Flutter 3.44.1 和 `--dart-define=APP_ENV=stable`。两条发布工作流都要传入实际内核摘要 `CORE_SHA256`、`MIHOMO_VERSION`、`MIHOMO_COMMIT`、`MIHOMO_RELEASE_DATE` 和 `CORE_BUILD_TIME`。签名、版本、内核构建和更新通道各自核验。正式版只接受当前 `main` 的提交。手动触发时可通过 `changelog` 提供更新日志，条目用换行或 `|` 分隔。工作流会先将日志变更提交到 `main`，再锁定最终提交做回归、构建和成品核验，全部通过才创建缺失的标签。

- 已提交日志后构建失败，从当前 `main` 重新发起一次手动运行，保留原版本号，不必重复填写已提交的日志。旧运行绑定的是写入日志前的提交。
- 仅当原标签仍指向当前 `main` 的同一提交且没有对应 Release 时，才允许用原标签重试。工作流不移动已有标签，也不覆盖已发布版本。若旧标签与当前 `main` 不同，旧运行会被拦截，请核对变更后使用新版本号。
- 打标签和发布前都要成功查询 Release 列表。查询失败先恢复网络或仓库权限，再按上述条件重试。
- 成品签名默认与本次签名密钥库中指定别名的证书核对。要独立固定发布身份，可将已知可信的发布证书 SHA-256 指纹填入仓库 Actions 变量 `RELEASE_CERT_SHA256`，接受有无冒号的十六进制值。未配置时仅验证与本次签名材料一致。工作流摘要同时记录提交、证书、APK、打包前与包内内核摘要，以及是否匹配 NDK 去符号结果。

来源：[Beta 工作流](../.github/workflows/slclash-android-beta.yml) · [正式版工作流](../.github/workflows/slclash-android-release.yml)
