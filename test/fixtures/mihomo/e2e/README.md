# RawConfig bridge fixtures

Each fixture pairs source YAML with reviewed RawConfig JSON. Go checks the serialized output against the reviewed snapshots. Dart exercises the source preservation and runtime overlay for each snapshot.

`rawconfig.json` is the original reviewed snapshot. Versioned snapshots record a change to the bridge contract. A compatible Mihomo upgrade can match an existing snapshot.

When the output changes, check out the exact official Mihomo release in a separate validation checkout and run from `core/`:

```sh
go mod tidy
go run ./configfixture/cmd/generate -baseline vX.Y.Z
```

The generator verifies that the tag and checked-out submodule commit match. Review the generated field differences, register the snapshot in [Dart E2E tests](../../../mihomo/e2e_compatibility_test.dart), and rerun the [Go and Dart validation](../../../../docs/development.md#检查).
