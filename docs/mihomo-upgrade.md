# Mihomo 升级与补丁退役

## 选择官方版本

日常只跟进官方稳定版。定时工作流从默认分支 `main` 加载，每日 03:20 UTC 检查远端 `beta`。工作流定义随正常发布进入 main 后才改变定时行为。以子模块实际提交和官方标签指向的提交判定关系，Alpha 只作观察。领先时不降级，历史分叉时停止。仅当官方稳定版包含当前提交且有新增提交时提议升级。

[工作流](../.github/workflows/mihomo-core-update.yml)先执行[上游评估](../scripts/mihomo_upgrade_review.py)，再整理 Go 依赖和构建。可用以下命令在仓库根目录预览报告。两个官方提交须已存在于子模块中。临时索引只用于按顺序检查补丁，不改子模块的工作区和真实索引。

```sh
python3 scripts/mihomo_upgrade_review.py --base "$CURRENT_SHA" --target "$LATEST_SHA" \
  --tag "$LATEST_TAG" --beta "$BETA_SHA" --output "$REPORT_FILE"
```

报告列出配置标签增删、公开接口变化、敏感字段、Android 相关路径、补丁重叠、发布说明和提交。字段可能改名、移动、换类型或仅调整默认值，须结合完整差异手工确认。验证失败时保留报告，区分未运行和失败的检查。禁止以补丁匹配成功代替行为验证。

扫描器同时检查 YAML、JSON、节点、代理组、Provider 与入站的 Go 标签。更新工作流在取得官方标签后，用 v1.19.25 到 v1.19.35 的十次稳定版变更校验扫描器。完整历史可在本地用 `REQUIRE_MIHOMO_HISTORY=1 python3 scripts/test_mihomo_release_history.py` 复查。该检查验证识别能力，具体运行行为由下面的各层回归覆盖。

## 机器人分支与人工适配

- 机器人维护 `codex/mihomo-core-vX.Y.Z` 草稿。每次从 beta 生成一笔提交，只允许子模块指针及 `core/go.mod`、`core/go.sum`。发布前重新读取远端 beta 和提案分支，检查父提交、作者、版本、路径和分叉，并以刚核验的远端提交作为推送条件。
- 需要人工适配时，从最新 beta 独立开 `fix/mihomo-vX.Y.Z`，不要改机器人分支。发布保护识别上述同版本远端适配分支和 `codex/mihomo-upstream-alignment`。本地未推送的分支对 GitHub 不可见。若旧提案已经分叉，禁止将其整条历史带回 beta。
- 手动 `dry_run` 仅验证，不推送、开 PR、合并或发布。合入前复核最新 beta、实际构建内核 SHA、测试记录与 UI 决策。合并和清理需要人工确认。

## Android TUN 默认值

新配置和未保存协议栈的配置使用 Mips，已有的 Mixed、System、gVisor 或 Mips 选择保持原样。旧配置保存的 Mixed 无法区分是历史默认还是手选，需要时可在 VPN 接管中切换。核对官方默认值、[客户端模型](../lib/models/clash_config.dart)、协议栈选项、运行 YAML 和 Android VPN 参数。若上游再次调整默认值，[配置桥接测试](../core/configfixture/upstream_options_test.go)会提示重新评估。

## 补丁审查

优先使用官方原生行为、公开配置或接口，其次由 Android 服务和 Go 包装层完成。只有可复现的缺陷或尚缺失的必要能力才在内核中维护最小改动。逐项评估[现有补丁及退出条件](../core/patches/mihomo/README.md)。同一补丁内各协议独立判断，能退出一部分时先缩减对应部分。

使用独立的、未打补丁的官方检出做对照，另用实际构建目录运行同一组行为测试。例如下面的用例仅使用官方公开 API，可分别在两个干净版本上复现重置期间的迟到回答，再验证客户端版本。

```sh
go -C "$OFFICIAL_CHECKOUT" test -count=1 "$PWD/core/configfixture/dns_reset_test.go"
go -C core test -count=1 ./configfixture -run TestDNSResetRejectsLateCacheWrite
```

调整补丁时同步审查加载顺序、内容哈希、测试登记和实际使用者。涉及文件为[构建工具](../plugins/setup/buildkit/build_tool/lib/src/mihomo_patcher.dart)、[仓库检查](../scripts/check_repo_health.py)和[行为检查](../scripts/check_mihomo_patch_contracts.py)。保留能通过公共接口验证的回归用例，移除仅依赖旧实现细节的探针。不得由更新机器人自动重写哈希或生成通过用快照。

## 配置与产品复核

1. 优先保留订阅原文、字段来源和官方默认行为。新增字段先验证真实 YAML、RawConfig、JSON、Dart 合成、按订阅覆写与最终解析。快照失配时逐项比对新旧输出，仅在确认变更后由人工执行 `go -C core run ./configfixture/cmd/generate -baseline vX.Y.Z`，并把评审版本加入 [Dart E2E](../test/mihomo/e2e_compatibility_test.dart)。相同快照无需重复生成。
2. 区分 Android VPN 的文件描述符启动参数与普通 TUN 配置。能解析但未传到 Android 启动路径的选项不提供无效按钮。协议级高级参数优先通过订阅与 YAML 保留。新增常用项需支持跟随、显式值、单项恢复和只读检查。官方删除能力时检查历史偏好与旧订阅兼容，先提醒再做取舍。
3. 检查节点身份、口令、私钥、请求头等字段的 MCP 默认投影、预览、差异和复制边界。真实凭据只保留在所属订阅和授权的原始配置流转路径，不能把展示占位符写进内核。
4. 保持统一备份 Worker v1 格式。Android 恢复读取 `profiles/` 中的订阅，动态覆写由 Mihomo 按订阅执行。`providers/` 中的兼容列表保留源节点，不承诺复现运行时覆写。仅有加密缓存且无法生成普通节点列表时，沿用导出失败路径，不在 ZIP 中额外写入解密后的节点。
5. 代理页设置中的「恢复订阅默认」只清除所选组的手动选择。检查 `default-selected`、无指定默认值、Provider 尚未就绪、切换订阅、重启和写入失败。`rematch` 参与路由，不作为媒体探测出口。
6. 按[开发说明](development.md)和[验证脚本](../scripts/validate_mihomo_core.sh)完成配置、Go、Flutter、JVM 和 ARM64 构建检查。Android VPN 实际授权、切网以及系统键盘交互另记实机证据，电脑端测试无法替代。
