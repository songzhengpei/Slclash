# Synthetic proxy-group fixtures

The generated YAML files contain Selector groups with 20, 100, 300, and 500 nodes. Use them in a separate Android test package for proxy-list rendering and node delay scenarios.

Regenerate from the repository root:

```powershell
python tools/perf/fixtures/generate_selector.py
```

See the [Android diagnostics harness](../README.md) for device and package selection.
