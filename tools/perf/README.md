# Android diagnostics harness

`phase4.py` is a Python and ADB utility for capturing Android startup, memory, UI, runtime IPC, VPN lifecycle, and background activity. It also provides node delay probes. Use a connected device and inspect `--help` for scenario options.

```powershell
python tools/perf/phase4.py --help
python tools/perf/phase4.py env --build-mode profile
python -m unittest tools/perf/tests/test_harness.py
```

## Build modes

- `debug` uses `com.slclash.app.dev` for instrumentation checks.
- `profile` uses `com.slclash.app.profile` for trace capture and profiling.
- `release` uses the signed CI APK `com.slclash.app` for production checks.

```powershell
flutter build apk --profile --target-platform android-arm64 --dart-define=PHASE4_PERF=true
adb install -r build/app/outputs/flutter-apk/app-profile.apk
python tools/perf/phase4.py vpn --build-mode profile --vpn-scenario all
```

Check device and package selection with `env` before running scenarios. Cold-start, idle navigation, and VPN lifecycle scenarios can stop the selected package or change its session. Use a test package for those runs. Use `--serial` to select a device when more than one is connected.

## Capture and interpretation

- `all` runs the default suite. Run `navigation`, `proxy`, `ipc`, `vpn`, and `power` explicitly for those scenarios.
- Captures default to the ignored `.perf-captures/phase4/` directory, with JSON and a readable summary. Use `--out` where a specific output location is useful.
- `compare` compares explicit captures. Match build mode, device, and scenario. Record the app revision for each capture. Formal baseline export accepts profile or release captures.
- VPN readiness is observed from both the service and TUN. Confirm actual traffic separately when testing end-to-end connectivity.

See [development setup](../../docs/development.md) and [synthetic proxy fixtures](fixtures/README.md).
