# SlClash 文档

[安装与使用](../README.md) · [English](../README_EN.md) · [任务与测试地图](repo-map.md) · [协作约定](../AGENTS.md)

## 使用与排查

| 问题 | 先看 |
| --- | --- |
| 流量、内核内存和规则命中怎么读？ | [仪表盘组件与统计口径](dashboard.md) |
| 为什么订阅原文和生效 YAML 不同？ | [配置合成、订阅源与备份](architecture.md) |
| VPN 已启动但流量没有被接管？ | [Android TUN 契约](android-tun-contract.md) · [原生服务排查](../android/service/README.md) |
| 如何在手机上查看本地运行记录？ | [Beta 与 Profile 运行体检](beta-diagnostics.md) |
| 如何让工具连接手机？ | [MCP 设置、工具权限和可选 ADB 桥](mcp.md) |

## 开发与验收

- [开发与发布](development.md)涵盖环境、构建、检查、签名和发布渠道。原生依赖见 [QuickJS 与 16 KB 对齐](../third_party/README.md)。
- [界面交付与评审](ui-renewal.md)记录定版组件、动效及同机基线。[Android 性能采集](../tools/perf/README.md)提供命令和[可生成的测试订阅](../tools/perf/fixtures/README.md)。
- [Go 包装层](../core/README.md)说明运行配置、内核调用和测试顺序。升级前核对 [Mihomo 补丁](../core/patches/mihomo/README.md)和 [RawConfig 回归样本](../test/fixtures/mihomo/e2e/README.md)。
