# Android performance harness

[phase4.py](phase4.py) collects Android startup, memory, frame, IPC, proxy, VPN and power data over ADB. Use it on a dedicated test installation. For the phone’s built-in event summaries, see [local diagnostics](../../docs/beta-diagnostics.md).

## Choose the correct build

| Build mode | Default application ID | Use |
| --- | --- | --- |
| `debug` | `com.slclash.app.dev` | Instrumentation checks |
| `profile` | `com.slclash.app.profile` | Same-device performance comparisons |
| `release` | `com.slclash.app` | Signed distribution build checks |

See the [same-device UI baseline](../../docs/ui-guidelines.md#动效与性能) for the reference build, scenarios and results. The harness records the checkout revision separately. Verify that the installed APK came from the revision under test. Standard Profile builds include trace marks. Follow the [build guide](../../docs/development.md) and use a higher version code for an upgrade.

## Run from the repository root

```sh
python3 tools/perf/phase4.py --help
python3 tools/perf/phase4.py env --build-mode profile
python3 tools/perf/phase4.py memory --build-mode profile
python3 -m unittest tools/perf/tests/test_harness.py
```

ADB is resolved from `--adb`, `ADB` or `ANDROID_ADB`, the Android SDK, then PATH. Use `--serial` if multiple devices are connected. Check the package and build mode in the environment output. Cold starts, navigation, VPN and power scenarios can stop the selected app or change device and session state. Save the initial state before testing and restore it afterwards.

- Inspect `--help` for individual scenarios. Use [synthetic profiles](fixtures/README.md) for repeatable proxy lists. Keep user subscriptions out of test data.
- Captures go under the ignored `.perf-captures/phase4/` directory unless `--out` overrides it. Keep raw device data local. The [schema](schema/result.schema.json) and [example](schema/example-result.json) describe the output format. The example contains synthetic values.
- Compare two saved runs with `python3 tools/perf/phase4.py compare --baseline a.json --current b.json`. Match device, build mode, content and session state. Separate refresh rates, first opens and repeats. Capture visual evidence outside timing windows.
- Report over-budget frames per action alongside the percentage. Suppressing idle animation changes the denominator. Separate UI and raster time, process CPU, and measured energy use. Check actual traffic independently of service and TUN status.
