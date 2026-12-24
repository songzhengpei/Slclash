# Synthetic selector profiles

Generate the test profiles locally from the repository root.

```sh
python3 tools/perf/fixtures/generate_selector.py
```

The [generator](generate_selector.py) writes `selector_20.yaml`, `selector_100.yaml`, `selector_300.yaml` and `selector_500.yaml` beside this file. Git ignores the outputs. Rerunning the command replaces them.

Each file contains a single `PERF` selector, numbered direct outbounds and a catch-all rule. Use a separate test installation for list layout, scrolling and delay UI. These direct outbounds do not measure the quality of remote proxies.

See the [Android performance harness](../README.md) for device and package selection.
