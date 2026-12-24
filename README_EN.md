<p align="center"><a href="README.md">简体中文</a> · <strong>English</strong></p>

# SlClash

SlClash is an Android proxy client built on [FlClash](https://github.com/chen08209/FlClash) and [Mihomo](https://github.com/MetaCubeX/mihomo). It supports `arm64-v8a` devices. Start a VPN, switch proxy groups and nodes, and inspect traffic from the dashboard.

[Download the stable APK](https://github.com/songzhengpei/Slclash/releases/latest) · [All releases and betas](https://github.com/songzhengpei/Slclash/releases) · [Documentation in Chinese](docs/README.md) · [Report an issue](https://github.com/songzhengpei/Slclash/issues)

## Interface

<p align="center">
  <img src="docs/images/readme/dashboard.png" width="32%" alt="Connected dashboard and live traffic">
  <img src="docs/images/readme/profiles.png" width="32%" alt="Profiles and usage">
  <img src="docs/images/readme/tools.png" width="32%" alt="Tools and settings">
</p>

<p align="center">
  <img src="docs/images/readme/editor.png" width="32%" alt="Editing the dashboard">
  <img src="docs/images/readme/proxies.png" width="32%" alt="Proxy groups and latency">
  <img src="docs/images/readme/media.png" width="32%" alt="GPT region checks">
</p>

The gray and black theme in light mode (top) and dark mode (bottom). These previews use the current `beta` Flutter widgets with fictional profiles, nodes, addresses, and measurements. Released versions may look different.

## Get started

1. Open **Profiles** and import a subscription URL, QR code, or local file. Select the profile to use.
2. In **Proxies**, expand a group, check latency, and choose a node. The runtime list includes nodes downloaded by providers.
3. On the **Dashboard**, choose Rule, Direct, or Global mode. Tap **Start** and approve Android’s VPN permission request. Tap the traffic chart for details, then press and hold the curve to inspect a sample.

## Everyday tasks

| Task | Where to start |
| --- | --- |
| Customize the dashboard | Long-press a widget to edit. Choose from nine widgets, seven enabled by default. Tap to replace, drag to reorder, and confirm to save. |
| Pause automatically | Under **Tools → Network & VPN**, configure trusted IP addresses, CIDR ranges, or foreground apps. A manual resume overrides the current trigger. Stopping ends the session. |
| Choose which apps use the VPN | Set the app scope in Tools. Review the active mode and routing rules under traffic settings. |
| Check nodes | In Profiles, open media checks, select GPT, YouTube, or Health, and tap Start. Opening the page or switching modes leaves manual checks idle. Each mode has its own cache. Scheduled health checks are optional. A GPT region result does not guarantee account access. |
| Diagnose a connection | Open requests, connections, resources, or logs in Tools. Beta and standard Profile builds offer [local diagnostics](docs/beta-diagnostics.md). The optional [MCP service](docs/mcp.md) is off by default. |

## Configuration and migration

Mihomo handles protocols, rules, and proxy groups. SlClash manages the Android VPN session and profiles. Inspect the effective YAML or add rules, groups, and scripts per profile. See [runtime configuration](docs/architecture.md) for how global and per-profile overrides interact.

Back up locally or over WebDAV. SlClash and [Clash Verge Rev](https://github.com/clash-verge-rev/clash-verge-rev) share the `/clash-verge-rev-backup` directory for subscription migration. Restoring subscriptions alone preserves app settings, scripts, and custom rules. Keep an original backup and review the restore scope before migrating.

For a private subscription archive across devices, [Mihomo Subscription Vault](https://github.com/songzhengpei/mihomo-subscription-vault) uses Cloudflare Workers and R2 to store snapshots, serve stable provider URLs, and export archives that SlClash can restore.

## Development and feedback

Development happens on `beta`. Stable releases come from `main`. See the [build guide](docs/development.md), [code and test map](docs/repo-map.md), and [UI baseline](docs/ui-renewal.md#动效与性能).

Use [Issues](https://github.com/songzhengpei/Slclash/issues) or [email](mailto:nudymanu@gmail.com) to share your app and Android versions, steps to reproduce, and expected behavior. Remove subscription URLs, credentials, node names, and real addresses before sharing logs or screenshots.

Thanks to the FlClash and Mihomo communities. Licensed under the [GNU GPL v3](LICENSE).
