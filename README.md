<p align="center"><strong>简体中文</strong> · <a href="README_EN.md">English</a></p>

# SlClash

SlClash 是基于 [FlClash](https://github.com/chen08209/FlClash) 和 [Mihomo](https://github.com/MetaCubeX/mihomo) 的 Android 代理客户端，仅支持 `arm64-v8a`。从仪表盘启停 VPN、切换策略组和节点，查看流量经过了哪里。

[下载正式版](https://github.com/songzhengpei/Slclash/releases/latest) · [所有版本与 Beta](https://github.com/songzhengpei/Slclash/releases) · [文档](docs/README.md) · [反馈问题](https://github.com/songzhengpei/Slclash/issues)

## 界面预览

<p align="center">
  <img src="docs/images/readme/dashboard.png" width="32%" alt="已连接的仪表盘与流量趋势">
  <img src="docs/images/readme/profiles.png" width="32%" alt="订阅配置与用量">
  <img src="docs/images/readme/tools.png" width="32%" alt="工具与设置">
</p>

<p align="center">
  <img src="docs/images/readme/editor.png" width="32%" alt="编辑仪表盘">
  <img src="docs/images/readme/proxies.png" width="32%" alt="策略组与节点延迟">
  <img src="docs/images/readme/media.png" width="32%" alt="GPT 地区检测结果">
</p>

上排为灰黑单色浅色，下排为同一主题的深色。预览由当前 `beta` 的 Flutter 组件渲染，订阅、节点、地址与读数均为示例。已发布版本的界面可能有所不同。

## 第一次使用

1. 在 **配置** 页打开订阅管理，通过链接、二维码或本地文件导入配置，选择要使用的订阅。
2. 在 **代理** 页展开策略组，查看节点、测试延迟并选择出口。动态下载的 Provider 节点会随运行配置载入。
3. 回到 **仪表盘**，选择规则、直连或全局模式，点「启动」并确认 Android VPN 授权。连接后点流量趋势可查看详情，长按曲线可查某一秒的读数。

## 日常使用

| 想做什么 | 从哪里开始 |
| --- | --- |
| 整理首页 | 长按仪表盘下方的组件进入编辑。9 个组件可选，默认显示 7 个。点卡面替换，按住拖动排序，完成后保存。 |
| 在特定网络或应用中暂停 | 在「工具 → 网络与 VPN」设置智能暂停。可按可信 IP/CIDR 或前台应用触发。手动恢复会暂时抑制自动暂停，手动停止会结束会话。 |
| 按应用分流 | 在「工具 → 分应用代理」选择 VPN 接管范围，在「流量与规则」检查生效模式与规则。 |
| 检查节点 | 在「配置 → 流媒体检测」选择 GPT、YouTube 或健康，再点「开始」。打开页面和切换项目均不触发手动检测。三项独立缓存，健康定时观测可单独开启。GPT 地区结果不能保证账号可用。 |
| 排查连接 | 在「工具」查看请求、连接、资源和日志。Beta 和标准 Profile 可选用[本地运行体检](docs/beta-diagnostics.md)。需要外部工具时可配置默认关闭的 [MCP 服务](docs/mcp.md)。 |

## 配置与迁移

Mihomo 负责协议、规则匹配与策略组。SlClash 管理 Android VPN 会话、订阅和运行配置。可在手机上查看生效 YAML，按订阅添加规则、策略组或脚本。全局与单订阅覆写的边界见[运行架构](docs/architecture.md)。

支持本地与 WebDAV 备份。与 [Clash Verge Rev](https://github.com/clash-verge-rev/clash-verge-rev) 双向迁移订阅时，WebDAV 共用 `/clash-verge-rev-backup` 目录。只恢复订阅可保留本机应用设置、脚本和自定义规则。更换设备前，请保留原备份并核对恢复范围。

需要在多台设备间共用订阅时，可自行部署 [Mihomo Subscription Vault](https://github.com/songzhengpei/mihomo-subscription-vault)。它通过 Cloudflare Workers 和 R2 保存订阅快照，提供固定 Provider 地址与可在 SlClash 恢复的归档。

## 开发与反馈

日常开发在 `beta`，正式版从 `main` 发布。参阅[开发与发布](docs/development.md)、[代码与测试地图](docs/repo-map.md)和[界面验收基线](docs/ui-renewal.md#动效与性能)。

可通过 [Issues](https://github.com/songzhengpei/Slclash/issues) 或 [邮件](mailto:nudymanu@gmail.com) 反馈。请附应用版本、Android 版本、复现步骤和预期结果。公开截图或日志前请移除订阅链接、密钥、节点名和真实地址。

感谢 FlClash、Mihomo 及社区贡献者。项目采用 [GNU GPL v3](LICENSE)。
