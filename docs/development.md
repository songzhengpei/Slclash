# 开发与发布

## 环境

从仓库根目录操作。首次使用时初始化 Mihomo 子模块。

```powershell
git submodule update --init --recursive
```

工具链以 [Android 版本目录](../android/gradle/libs.versions.toml) 和 [Beta 工作流](../.github/workflows/slclash-android-beta.yml) 为准。Windows 本机可在 Command Prompt 运行 [dev-env.bat](../dev-env.bat)，然后在同一窗口执行构建。PowerShell 使用以下环境变量。其他机器按实际安装目录调整 SDK 路径。

```powershell
$slclashCache = Join-Path (Get-Location).Path '.dev-tools'
$env:Path = "D:\Code\Tools\Go\go\bin;D:\Code\Tools\flutter\bin;D:\Code\Tools\Android\Sdk\platform-tools;$env:Path"
$env:GRADLE_USER_HOME = Join-Path $slclashCache 'gradle'
$env:GOPATH = Join-Path $slclashCache 'go-pkg'
$env:GOMODCACHE = Join-Path $env:GOPATH 'mod'
$env:GOCACHE = Join-Path $slclashCache 'go-cache'
$env:PUB_CACHE = Join-Path $slclashCache 'pub-cache'
$env:ANDROID_HOME = 'D:\Code\Tools\Android\Sdk'
$env:ANDROID_NDK = Join-Path $env:ANDROID_HOME 'ndk\28.2.13676358'
```

## 构建与安装

```powershell
flutter pub get
flutter build apk --debug --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

Gradle 在 CMake 和 native library 合并前调用 Go 构建工具。单独调试 Go 构建时，在根目录执行 `plugins\setup\buildkit\run_build_tool.cmd android --arch arm64`，Linux CI 使用对应的 [shell 启动脚本](../plugins/setup/buildkit/run_build_tool.sh)。构建工具把 `libclash.so` 和 C 头文件输出到 `libclash/android/`，并复制到 `android/core/src/main/` 对应的 `jniLibs` 和 `cpp/includes` 目录。构建会应用 [Mihomo 补丁](../core/patches/mihomo/README.md)。

默认 debug 包为 `com.slclash.app.dev`，profile 包为 `com.slclash.app.profile`，正式签名包为 `com.slclash.app`。本地没有配置正式签名时，release 构建也使用 `.dev` 后缀。常用包名和签名分支由 [应用 Gradle 配置](../android/app/build.gradle.kts) 定义。

Debug、Profile、Beta 和正式版共用定版界面。用 `flutter build apk --profile --target-platform android-arm64` 构建实机对照包，覆盖前核对签名、版本码和 VPN 状态。参见[界面交付与评审](ui-renewal.md)。[运行体检](beta-diagnostics.md)仅向标准 Profile 和满足包名、签名与渠道条件的 Beta 开放。调试签名的本地 release 不能验证正式覆盖安装。

## 检查

```powershell
flutter analyze --no-fatal-infos lib test
flutter test test/views/profiles/media_check_test.dart
flutter test test/build_channel_contract_test.dart test/services/diagnostics/beta_diagnostics_test.dart
```

- 改动生成模型、Provider 或数据库 schema 时，先执行 `flutter pub get`，再执行 `dart run build_runner build --delete-conflicting-outputs`。
- Android 服务可在 `android/` 运行 `.\gradlew.bat :service:testDebugUnitTest`。
- 改动 Go 依赖时，在 `core/` 运行 `go mod tidy`。配置回归需要先由 Flutter 生成运行 YAML，然后执行 Go 检查。

```powershell
flutter test test/mihomo/runtime_config_regression_test.dart test/mihomo/runtime_config_ownership_test.dart test/mihomo/e2e_compatibility_test.dart
go -C core test ./configfixture ./providerbridge
go -C core/Clash.Meta test ./tunnel/statistic
```

内核升级 CI 的完整检查顺序见 [validate_mihomo_core.sh](../scripts/validate_mihomo_core.sh)。

升级 Mihomo 时，用[补丁行为测试](../scripts/check_mihomo_patch_contracts.py)复核下载跳转。移除 `https-redirect-guard.patch` 前，先在未应用该补丁的上游版本验证合法 HTTPS 跳转、拒绝降级和跨源凭据隔离，再同步调整补丁清单与测试登记。

### Android 16 KB 页兼容检查

QuickJS 使用[仓库内的原生依赖与版本替换规则](../third_party/README.md)。升级 Flutter、NDK、插件或预编译库后，用实际交付的 arm64 APK 检查。以下命令在仓库根目录执行，按实际产物替换路径。

```powershell
python -B scripts/test_verify_release_apk.py
$apk = 'build/app/outputs/flutter-apk/app-arm64-v8a-release.apk'
python -B -c "import sys; sys.path.insert(0, 'scripts'); from verify_release_apk import packaged_digest; print(packaged_digest(sys.argv[1]))" $apk
& "$env:ANDROID_HOME/build-tools/36.0.0/zipalign.exe" -c -P 16 4 $apk
```

Beta 和正式版共用 [APK 检查](../scripts/verify_release_apk.py)。每个 arm64 动态库的 ELF 加载段都须满足至少 16 KB 的对齐要求和地址偏移同余。未压缩库还须检查 ZIP 数据起点。压缩库解包后仍须满足 ELF 要求。验包同时核对必需库，包含 QuickJS。

在 4 KB 和 16 KB Android 环境分别运行 `adb -s <设备> shell getconf PAGE_SIZE`，应分别得到 4096 和 16384。检查首次冷启，再通过实际脚本入口验证返回配置、中文嵌套数据、异常传递和错误后再次执行。使用转译环境时另核实包的 `primaryCpuAbi` 及进程读到的页大小。详见 [Android 页大小指南](https://developer.android.com/guide/practices/page-sizes)。

## 发布

- Beta 从 `beta` 手动触发，标签为 `YYYY.MM.DD-beta`，产出 GitHub prerelease。工作流按 Go 源码、子模块提交和工具链缓存原生构建产物。
- 正式版先将 `beta` 合入 `main` 并推送，再推送 `vX.Y.Z` 或 `X.Y.Z` 标签。也可以从 `main` 手动触发正式版工作流。正式版重新编译 Go 内核。
- [Mihomo 更新工作流](../.github/workflows/mihomo-core-update.yml) 检查官方稳定版并维护面向 `beta` 的草稿 PR。参见[升级、产品评估和补丁退役](mihomo-upgrade.md)。合入前检查该提交的兼容性、Android 构建结果和产品影响。

```powershell
gh workflow run slclash-android-beta.yml --ref beta -f tag="YYYY.MM.DD-beta"
gh workflow run slclash-android-release.yml --ref main -f tag="vX.Y.Z"
```

### Beta 覆盖安装核验

Beta 使用 Flutter 3.44.1 和 `--dart-define=APP_ENV=beta` 构建 arm64-v8a release 包，包名为 `com.slclash.app`。版本名固定为 `9.9.9`，避免提示更新到较早的正式版。覆盖安装看 Android 的 `versionCode` 和签名，独立的 Profile 包不参与比较。

需要从指定正式版升级时，用 `adb shell pm path com.slclash.app` 定位已安装的 base.apk，拉取后用 `apksigner verify --print-certs` 和 `aapt2 dump badging` 读取签名证书 SHA-256 与版本码。将两者分别作为 `-f expected_cert_sha256=...` 和 `-f installed_version_code=...` 追加到上面的 Beta 命令。CI 要求签名匹配且新版本码更高，检查通过并上传构建产物后才创建新标签。已存在的标签不会被改写。发布后下载附件，复核签名、包名、版本码与架构。

### 正式版核验与重试

正式版使用 Flutter 3.44.1 和 `--dart-define=APP_ENV=stable`。两条发布工作流都要传入实际内核摘要 `CORE_SHA256`、`MIHOMO_VERSION`、`MIHOMO_COMMIT`、`MIHOMO_RELEASE_DATE` 和 `CORE_BUILD_TIME`。签名、版本、内核构建和更新通道各自核验。正式版只接受当前 `main` 的提交。手动触发时可通过 `changelog` 提供更新日志，条目用换行或 `|` 分隔。工作流会先将日志变更提交到 `main`，再锁定最终提交做回归、构建和成品核验，全部通过才创建缺失的标签。

- 已提交日志后构建失败，从当前 `main` 重新发起一次手动运行，保留原版本号，不必重复填写已提交的日志。旧运行绑定的是写入日志前的提交。
- 仅当原标签仍指向当前 `main` 的同一提交且没有对应 Release 时，才允许用原标签重试。工作流不移动已有标签，也不覆盖已发布版本。若旧标签与当前 `main` 不同，旧运行会被拦截，请核对变更后使用新版本号。
- 打标签和发布前都要成功查询 Release 列表。查询失败先恢复网络或仓库权限，再按上述条件重试。
- 成品签名默认与本次签名密钥库中指定别名的证书核对。要独立固定发布身份，可将已知可信的发布证书 SHA-256 指纹填入仓库 Actions 变量 `RELEASE_CERT_SHA256`，接受有无冒号的十六进制值。未配置时仅验证与本次签名材料一致。工作流摘要同时记录提交、证书、APK、打包前与包内内核摘要，以及是否匹配 NDK 去符号结果。

来源：[Beta 工作流](../.github/workflows/slclash-android-beta.yml) · [正式版工作流](../.github/workflows/slclash-android-release.yml)
