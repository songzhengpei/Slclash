# Android 本地依赖

## QuickJS 0.3.6

[依赖解析](../android/build.gradle.kts)使用仓库内的 Maven 目录。下表记录上游原件及校验值。验证打包后的动态库与 ZIP 对齐请按[APK 检查步骤](../docs/development.md#android-16-kb-页兼容检查)执行。

`flutter_js` 0.8.3（`pubspec.lock` 中的 `c0e10a5`）请求的 0.3.5 只按 4 KB 对齐。[上游修复](https://github.com/fast-development/android-js-runtimes/pull/5)将链接页大小设为 65536 字节。[0.3.6 源码](https://github.com/fast-development/android-js-runtimes/tree/0f72f7409ff610b33b0e09bd9460213f0e487bf0)对应下面的 JitPack 原件。

| 文件 | SHA-256 |
| --- | --- |
| [AAR](https://jitpack.io/com/github/fast-development/android-js-runtimes/fastdev-jsruntimes-quickjs/0.3.6/fastdev-jsruntimes-quickjs-0.3.6.aar) | `cc447acdc47b9ff9d1c256563b56d398fd04a6bd3a904684ab34be4b8ddfa43b` |
| [POM](https://jitpack.io/com/github/fast-development/android-js-runtimes/fastdev-jsruntimes-quickjs/0.3.6/fastdev-jsruntimes-quickjs-0.3.6.pom) | `fe513718c78e2791307501d5de674ac151a446167fee739da330baf7a6b11ea8` |
| AAR 内 `jni/arm64-v8a/libfastdev_quickjs_runtime.so` | `ef1da2b9cb841db161258b2dd1ee3d57e4119d6427fb585783682efaf26dc68e` |

仅该模块的 0.3.5 请求会替换为 0.3.6。保留原始 AAR，应用仍只交付 arm64-v8a。

升级时核对插件请求版本、原始 AAR 和 POM，按 Maven 坐标更新目录、替换规则和摘要。插件已直接请求兼容版本时，可移除对应的版本替换。其他依赖已有缓存后，在 `android/` 运行以下命令，另用 `releaseRuntimeClasspath` 和 `debugRuntimeClasspath` 复查。

```powershell
.\gradlew.bat --offline :app:dependencyInsight --configuration profileRuntimeClasspath --dependency fastdev-jsruntimes-quickjs
```

用 NDK 的 `llvm-readelf -lW` 检查最终 APK 内每个 arm64 库的 LOAD 段对齐至少为 16384 且文件偏移与虚拟地址模 16384 同余。用 `llvm-nm -D --defined-only` 核对 Flutter FFI 所需的导出符号，再验证脚本覆写的正常结果和错误路径。ZIP 对齐检查不能替代 ELF 检查。
