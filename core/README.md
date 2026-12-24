# Go 包装层索引

Android 的 `libclash.so` 从本目录的 cgo 包构建。上游是 Git 固定的 `Clash.Meta` 子模块，应用改动从包装层开始定位。

| 任务 | 入口 | 约束 |
|---|---|---|
| 原生调用 | [lib.go](lib.go) 的 `invokeAction` → [action.go](action.go) | [回调](action_callback.go)以 sync.Once 保证最多释放一次。只有允许超时的异步读取有 190 秒截止时间，异步写入等待实际回调，事件监听器独立管理 |
| 运行配置 | [hub.go](hub.go)、[candidate.go](candidate.go) | 复核来源摘要、应用阶段、失败回滚与保留的运行配置，不用文件存在推断应用成功 |
| 选择与节点 | [selection.go](selection.go)、[providerbridge](providerbridge/) | 检查选择代次和实际 Provider 来源，不能仅遍历订阅静态节点 |
| 仪表盘统计 | [连接与规则](dashboard_insights.go)、[运行时内存](dashboard_runtime.go)、[统计口径](../docs/dashboard.md) | 区分 Go 内核内存、服务进程 RSS、规则命中次数和传输字节。无可用读数时保留缺失状态 |
| Android TUN | [lib.go](lib.go) 的 `startTUN` → [选项](tun/options.go) | 使用 Android 已建的文件描述符及其地址族，MTU 9000。上行 DNS 更新另见 [dns_handover.go](dns_handover.go) |
| 上游维护 | [补丁说明](patches/mihomo/README.md)、[加载顺序](../plugins/setup/buildkit/build_tool/lib/src/mihomo_patcher.dart) | 按[审查清单](../scripts/check_repo_health.py)核对补丁。子模块应用后可见预期差异，不提交生成库或补丁后的子模块指针 |

## 配置验证

在仓库根目录使用独立干净副本并初始化子模块。完成 Flutter 依赖准备后运行以下命令。补丁会写入子模块，配置测试消费同一副本本轮生成的样本。

```bash
set -euo pipefail
root="$PWD"
python3 scripts/check_repo_health.py
flutter test test/mihomo
(cd plugins/setup/buildkit/build_tool && dart pub get --enforce-lockfile &&
  dart run bin/build_tool.dart --root-dir "$root" patch-mihomo)
go -C core test -count=1 ./configfixture ./providerbridge
go -C core/Clash.Meta test -count=1 ./tunnel/statistic
python3 scripts/check_mihomo_patch_contracts.py
```

宿主机验证覆盖配置桥接、补丁行为和部分 Android 参数。授权、真实网络切换、路由与 TUN 接管按 [原生索引](../android/service/README.md) 实测。
