# 从解码器到使用位置

[对应清单](consumers.tsv)来自本次实际打包的 Mihomo 副本。固定子模块 0455d0d，应用仓库现有补丁。分析使用 Android ARM64、with_gvisor 与 cmfa。未增加内核补丁。配置入口为 [common.go](../../../core/common.go) 中的 config.ParseRawConfig 与 hub.ApplyConfig。

## 读表

每行可用路径关联[默认、控件及协议清单](../field-inventory.tsv)。星号代表列表成员或动态键。具名对象在编辑和来源追踪时按唯一名称定位，重名或类型改变需复核。Protocol 列列出适用分支，未列出时参考父层或对应的二次解析器。

- 共 65 个顶层键，1,261 行。D1 147 行，D2 646 行，D3 420 行，D4 48 行。
- 1,090 行定位到类型匹配的 Go 字段访问，154 行定位到所在容器的字段访问，3 行是协议分派。扫描器列出各类型的一个样本位置，读取、赋值和拷贝都可能形成访问。路径存在多种协议时，命中的样本不能替其他协议证明已使用。
- 10 行保留兼容、平台不适用或已经移除。剩余 2 个声明和 2 个元素路径未找到直接消费，分别为 experimental.fingerprints 和 VLESS 的 ws-headers。VLESS 实际读取 ws-opts.headers。仅声明的项按未知对待。
- 实际读数以上次服务确认、当前回读和 Android 回执为准。列表中的静态位置不能证明本次命中规则、绑定成功、服务器可达或请求通过。每个协议的可编辑覆盖见[控件测试](controls.md)。RawConfig 缺省与显式空值分别展示；若规范化器已经抹去区别，需核对原文。

## 关键使用位置

|配置|解析、应用与边界|
|---|---|
|DNS、IPv6、hosts、嗅探|config/config.go 的解析结果交给 hub/executor/executor.go 中的 updateDNS、updateHosts、updateSniffer。DNS 的 IPv6 受总开关约束，Android 地址族和系统 DNS 另查设备回执。|
|TUN、应用范围|Android VPN 由 VpnService.Builder 建立。内核 TUN 配置、SlClash 传入参数、系统接口读数分别记录。参见 [Android 核查](android.md)。|
|节点、组、提供方、规则|adapter/parser.go、adapter/outboundgroup/parser.go、adapter/provider、rules/provider 完成类型分派和装载，updateProxies 和 updateRules 交给隧道。内联 payload 在部分 file/http 路径也可作回退。一次受控请求只说明这一次的结果。|
|监听、转发与控制器|updateListeners、updateTunnels 和 hub/hub.go 的 applyRoute 分开核对。allow-lan 关闭也须检查独立监听器和转发。认证、密钥、证书只在必要编辑处处理。|
|通用字段、时间与资源|updateGeneral 设置模式、进程匹配、保活、UA 和并发。updateNTP、updateProfile 和 updateUpdater 还受开关与运行时机控制。iptables 有 GOOS 检查。global-client-fingerprint 在 parseGeneral 只触发移除提示。|

## 重建

在仓库根目录先准备和构建一致的独立 core 副本，指定 CORE_DIR，使用项目的 Go 工具链执行以下命令。

```sh
python3 tool/runtime_schema.py --check
CORE_DIR=/path/to/patched/core bash tool/runtime_consumers/collect.sh --check
```

[类型扫描器](../../../tool/runtime_consumers/scan.go) 使用 go/types 的选择表达式，不使用字符串同名搜索。为导出分析包关闭 CGO，最终 APK 的原生库使用 CGO。未补丁副本或不同构建标记可能导致源码行号差异。矩阵不能替代按协议、操作系统及真实服务的逐项行为验收。
