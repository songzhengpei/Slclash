<p align="center"><a href="README.md">简体中文</a> · <strong>English</strong></p>

# SlClash

SlClash is an Android proxy client built on FlClash and Mihomo. It supports `arm64-v8a` devices.

Get the APK from [GitHub Releases](https://github.com/songzhengpei/Slclash/releases). See the [build and release guide](docs/development.md) for development.

## Features

- Single-process Android `arm64-v8a` architecture running Mihomo on demand. Import profiles and subscriptions, compose 3-layer per-profile overrides (JS script, added rules, and YAML patch) without mutating source files, and manage proxy groups, rules, providers, connections, and traffic.
- Route traffic through Android VPN with per-app access control and Smart Pause triggered by trusted IP/CIDR networks or selected foreground apps.
- Built-in Tailscale Home & Device Networking for private subnet routes and Tailscale devices (`100.64.0.0/10`), status and device inspection with Disco ping, optional control/DERP proxy selection, and local Wi-Fi preference.
- Run GPT, YouTube, and node health checks independently against runtime leaf proxies.
- Built-in Streamable HTTP [MCP server](docs/mcp.md) (disabled by default) for diagnostics, route tracing, runtime control, and previewed, reversible config overrides.
- Back up locally or through WebDAV, migrate subscriptions from Clash Verge Rev, or restore a [Mihomo Subscription Vault](https://github.com/songzhengpei/mihomo-subscription-vault) archive.

## Screenshots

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

SlClash is based on [FlClash](https://github.com/chen08209/FlClash) and [Mihomo](https://github.com/MetaCubeX/mihomo). See the [documentation index](docs/README.md) for maintenance notes.
