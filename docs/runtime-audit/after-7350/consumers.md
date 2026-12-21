# 从解码器到使用位置

[对应清单](consumers.tsv)来自本次实际打包的 Mihomo 副本。固定子模块 0455d0d，应用仓库现有补丁。分析使用 Android ARM64、with_gvisor 与 cmfa。7363 使用[补丁清单](../../../core/patches/mihomo/README.md)中的 24 个补丁。UDP 的实际分流和流量计数见[分组验证](udp.md)，配置与构造检查见[UDP 编辑](packet-editor.md)。配置入口为 [common.go](../../../core/common.go) 中的 config.ParseRawConfig 与 executor.ApplyConfig。应用会话单独管理控制器、转发与对外 DNS 监听。

## 读表

每行可用路径关联[默认、控件及协议清单](../field-inventory.tsv)。星号代表列表成员或动态键。具名对象在编辑和来源追踪时按唯一名称定位，重名或类型改变需复核。Protocol 列列出适用分支，未列出时参考父层或对应的二次解析器。

- 共 65 个顶层键，1,261 行。D1 147 行，D2 646 行，D3 420 行，D4 48 行。
- 1,090 行定位到类型匹配的 Go 字段访问，154 行定位到所在容器的字段访问，3 行是协议分派。扫描器列出各类型的一个样本位置，读取、赋值和拷贝都可能形成访问。路径存在多种协议时，命中的样本不能替其他协议证明已使用。
- 10 行保留兼容、平台不适用或已经移除。剩余 2 个声明和 2 个元素路径未找到直接消费，分别为 experimental.fingerprints 和 VLESS 的 ws-headers。VLESS 实际读取 ws-opts.headers。仅声明的项按未知对待。
- 实际读数以上次服务确认、当前回读和 Android 回执为准。列表中的静态位置不能证明本次命中规则、绑定成功、服务器可达或请求通过。每个协议的可编辑覆盖见[控件测试](controls.md)。RawConfig 缺省与显式空值分别展示；若规范化器已经抹去区别，需核对原文。

## 关键使用位置

|配置|解析、应用与边界|
|---|---|
|DNS、IPv6、hosts、嗅探|config/config.go 的解析结果交给 hub/executor/executor.go 中的 updateDNS（同时发布 Hosts）与 updateSniffer。DNS 的 IPv6 受总开关约束，Android 地址族和系统 DNS 另查设备回执。|
|TUN、应用范围|Android VPN 由 VpnService.Builder 建立。内核 TUN 配置、SlClash 传入参数、系统接口读数分别记录。参见 [Android 核查](android.md)。|
|节点、组、提供方、规则|adapter/parser.go、adapter/outboundgroup/parser.go、adapter/provider、rules/provider 完成类型分派和装载，updateProxies 和 updateRules 交给隧道。内联 payload 在部分 file/http 路径也可作回退。一次受控请求只说明这一次的结果。|
|监听、转发与控制器|标准和独立监听取自 updateListeners。顶层转发、控制器和 DNS 端口实际由[应用会话管理](services.md)，不能只看静态表中的上游函数。allow-lan 关闭也须检查独立监听器和转发。认证、密钥、证书只在必要编辑处处理。|
|通用字段、时间与资源|updateGeneral 设置模式、进程匹配、保活、UA 和并发。updateNTP、updateProfile 和 updateUpdater 还受开关与运行时机控制。iptables 有 GOOS 检查。global-client-fingerprint 在 parseGeneral 只触发移除提示。|

## 重建

在仓库根目录先准备和构建一致的独立 core 副本，指定 CORE_DIR，使用项目的 Go 工具链执行以下命令。

```sh
python3 tool/runtime_schema.py --check
CORE_DIR=/path/to/patched/core bash tool/runtime_consumers/collect.sh --check
```

[类型扫描器](../../../tool/runtime_consumers/scan.go) 使用 go/types 的选择表达式，不使用字符串同名搜索。为导出分析包关闭 CGO，最终 APK 的原生库使用 CGO。未补丁副本或不同构建标记可能导致源码行号差异。矩阵不能替代按协议、操作系统及真实服务的逐项行为验收。

## 7352 按协议拆分

[逐协议清单](branches.tsv)把同名字段按解码分支分开，保留 Go 类型、声明、是否必填、解码前初值和该声明的访问位置。共 1,851 条，其中出站 958、独立入站 809、组 84。同一声明可在不同分支出现。关联 [总清单](consumers.tsv) 查控件分类、使用限制与来源，上层托管限制优先。只列主解码器和它们引用的结构体。插件、smux 等由其他解码器展开的动态键仍需查总清单。内联节点复用出站路径。

[核查程序](../../../tool/runtime_consumers/decoder/audit.py)从固定版本提取主解码器分派及构造初值。在宿主机使用 with_gvisor 和 cmfa 运行 Mihomo 的 structure.Decoder。读取 Flutter 编辑模型测试的合成 YAML 往返结果，28 种出站、20 种独立监听和 4 种策略组全部成功解码。逐项删去 136 个主对象必填字段，均被相应解码器拒绝。嵌套项的必填标签只在父结构参与解码时适用。没有通过这一步创建节点、监听、下载提供方或发起握手。Go 类型访问仍按 Android ARM64 导出包读取。

- zero 表示 Go 类型零值，nil 表示未初始化，后续构造器仍可能改写。25 个非零初值由同一程序生成[提示数据](../../../lib/services/mihomo_config/runtime_decoder_seeds.dart)。页面只在缺省时解释，显式空、false、0、null 保持原文。例如独立 TUIC 和 ShadowQUIC 的 max-idle-time 分别为 15,000 和 30,000 毫秒。上层选项和同名节点选项不能互相套用。
- 3 个声明没有找到同类型访问。adapter/outbound/masque.go 将 name-cert-verify 标为占位项，adapter/outbound/openvpn.go 将 UDP 能力写死为 true，adapter/outbound/vless.go 改读 ws-opts.headers。保留订阅字段，并在协议专页和详情提示。与总清单只看路径相比，这里新增发现前两项。通用 experimental.fingerprints 仍未确认。
- 引用位置可能是赋值或转交，无法独自证明实际流量使用了该值。网络实效和回退测试另见[7352 本地实验](listeners.md)。

复跑时先将 CORE_DIR 指向构建使用的已打补丁副本。在仓库根目录运行下列命令。去掉 --check 会更新清单和解码初值文件。只使用测试自带的合成样例。

```sh
CORE_DIR=/path/to/patched/core bash tool/runtime_consumers/collect.sh --branches --check
flutter test --no-pub test/views/runtime_protocol_walk_test.dart
```


## 7356 嗅探行为与边界

[进程隔离的测试](../../../core/runtime_sniffer_test.go)先安装每份配置，核对运行开关，再用同一份解析结果构造 Mihomo 的嗅探分派器。两端通过内存管道传递 HTTP 首包或 TLS ClientHello。12 个场景验证仅识别域名、改写目标、协议单独设置优先、端口过滤、纯 IP 开关、已有域名、强制域名、DNS 映射、源和目标网段跳过、识别后排除域名。最后再关闭嗅探并检查回读。

当只识别域名时，原主机名和目的 IP 保持不变。覆盖目标时，目标改为识别出的域名，旧目的 IP 被清除。测试未覆盖 QUIC、分片、真实 VPN 捕获或设备权限。手机上的每条流量是否实际通过这段分派，需要设备侧证据。

## 7359 复核 · 切换订阅

使用 7359 实际构建的固定版副本重建两张表，再以 `--branches --check` 复跑。最初的检查发现记录过期。对比上一版逐列核对后，1,261 行表中 44 行只移动了行号，14 行规则提供方字段的入口改为 ParseRuleProviderWithOptions，global-ua 的样本位置新增按规则提供方取值的使用点。另有 5 行补记 7358 已从文本改成选项的控件，包括 XHTTP 模式和数个 Restls 版本提示。按协议拆分后的 1,851 行表中，35 行只移动了行号，另有 6 行控件类型同步。没有修改解码初值，3 处缺少直接选择器的声明仍按原边界处理。[实测详情](isolation.md)

## 7360 按实际分支识别控件

此前分支表的控件列按路径从总清单复制，无法表达同名异构字段。现在 [Flutter 矩阵](../../../test/views/runtime_protocol_matrix_test.dart)逐条构造协议和插件父级，将控件分类与往返样本同时导出。[核查程序](../../../tool/runtime_consumers/decoder/audit.py)按路径和协议联合查找，任一声明缺少对应控件或总清单路径会使检查失败。

1,851 条声明全部对应。29 行分类更正，包括监听用户的列表或对象、令牌的列表或文本、不同协议下的混淆分支、传输选择和跳跃间隔。路径总表保留跨协议类型，查看具体协议请以 [branches.tsv](branches.tsv) 为准。3 处缺乏直接选择器的声明仍然保留。这里核实控件映射和模型往返，逐屏交互和实际请求各有单独验证。[本轮实测](datagram.md)

## 7361 节点认证与信任

重跑 Android ARM64 的清单和逐协议核查。总表 1,261 行、协议分支表 1,851 行。GOST Relay 新增的是内核内部传入的证书池，订阅不能给这个字段赋值。清单更新了访问行号和 TrustTunnel 的拥塞控制、BBR 控件分类。[本机交互记录](accounts.md)逐项区分握手、请求和远端实效。
