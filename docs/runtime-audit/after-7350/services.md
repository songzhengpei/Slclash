# 7356 端口、认证与解析切换

[端口起点](listeners.md) · [DNS 与校时](dns-clock.md) · [独立复核](independent.md) · [施工单](tasks.csv)

## 工具 → 运行配置 → 端口与监听

以前只能核对标准端口和独立监听。现在向下滚动还可以查看 DNS 监听、本地控制器、旧式 Shadowsocks、VMess、TUIC 和逐条转发。只展示配置启用的项目。点击相应行进入编辑，转发走原有列表。这里不会列出账号、服务地址、目标名称或证书路径。

有当前订阅、同一份已提交配置和相应的内核回读，才区分已启动和未启动。全局视图、未保存的修改、过期、旧版本和缺少回执时显示「启动未核实」。按顺序配对的项目还要核对解析数量和回执格式。超过 512 条时不生成逐条启动回执。端口已经绑定只说明本地服务已启动，外部访问、协议握手、证书、最终转发仍需分别验证。

以下为合成数据的 Flutter 组件截图。左列是原有弹窗，右列滚动到新增内容。两种屏宽分别使用正常字号和 1.3 倍字号。图中的部分停止状态用于测试显示，真实应用遇到端口冲突会拒绝确认并尝试恢复上一版。

|原界面|新增状态与编辑入口|
|---|---|
|![灰黑浅色 384](screens/services/before-gray-light-384.png)|![灰黑浅色 384](screens/services/after-gray-light-384.png)|
|![灰黑深色 384](screens/services/before-gray-dark-384.png)|![灰黑深色 384](screens/services/after-gray-dark-384.png)|
|![蓝白浅色 320](screens/services/before-blue-light-320.png)|![蓝白浅色 320](screens/services/after-blue-light-320.png)|
|![蓝白深色 320](screens/services/before-blue-dark-320.png)|![蓝白深色 320](screens/services/after-blue-dark-320.png)|

## 运行前后

|原来|现在|本机证据|
|---|---|---|
|旧式服务遇到已占用的端口，可能只记日志。TCP 失败后 UDP 还在接收。|先取得需要的套接字，失败释放整批。VMess 关闭未完成的服务。TUIC 保留相同配置的已有实例，显示内核实际采用的限制。|[冲突与释放](../../../core/runtime_forward_test.go)|
|顶层转发没有逐条确认，分组名中的斜杠也可能干扰键解析。|应用直接调用固定内核的 TCP 和 UDP 构造函数，按结构化键持有实例。双方都需要的条目缺一即失败。|[转发所有权](../../../core/runtime_forward.go) 与 [本机 HTTP 响应](../../../core/runtime_listener_test.go)|
|控制器异步打开，切换地址可能丢失鉴权参数。关闭 HTTP 服务无法回收已升级的长连接。|同步绑定回环端口，依赖通过后开始服务，切换时主动关闭旧流。兼容接口改变地址仍保留认证与跨域设置。嵌入式控制器不启用独立的调试分析入口。|[占用与回退、密钥切换、暂停恢复、WebSocket 断开](../../../core/runtime_controller_test.go)|
|DNS 服务对象存在，却无法确认 TCP 及 UDP 是否都启动。旧请求可能读到下一配置的 Hosts。|应用会话持有两个端口和对应处理器，内部解析与对外监听分开确认。端口 0 只关闭外部监听。解析器、角色、映射、服务与 Hosts 一起发布，保留已发出请求使用的 Hosts。|[两个传输协议、同址三轮切换、零端口、同域不同地址](../../../core/runtime_dns_test.go)|
|旧连接可能分别读取不同版本的访问范围、免密策略和认证器。|默认 HTTP、SOCKS 和混合端口在接入时使用同一份策略。独立配置的认证器保持原行为。已有连接沿用接入时的要求，密钥变更不会替用户踢掉所有既有代理连接。|[策略与并发测试](../../../core/patches/mihomo/atomic-access.patch) 与 [延迟握手](../../../core/runtime_handshake_test.go)|

本地控制器只允许回环地址。手机上的其他应用也可能访问本地端口，建议设置密钥。原内核把 DoH 路由挂在控制器 API 的认证范围之外，两处字段已单独说明。

## 复查与回退

应用的运行锁无法约束内核后台接收连接、DNS 查询和日志协程。主机竞争检测在切换时记录到地址列表、认证器、日志级别、解析器、IPv6、Hosts 与 IP4P 的并发读写。使用项目的[补丁清单](../../../core/patches/mihomo/README.md)保留固定内核版本。DNS 与转发使用已有协议处理器。静态消费者表的 PatchTunnel 位置仍指内核类型访问，Android 实际绑定入口是上表的应用包装层。

完成项目的 patch-mihomo 步骤后可在仓库根目录运行以下检查。主机测试选取非 JNI 桥接源码，使用 CGO 启动 Go 竞争检测。所有请求都使用合成数据和本机服务。

```sh
bash scripts/test_runtime_reload_race.sh
CGO_ENABLED=0 python3 scripts/check_mihomo_patch_contracts.py
flutter test --no-pub --dart-define-from-file=tool/ui_profile.json test/views/runtime_readings_test.dart
```

本轮未改变订阅持久化格式。源码回退需将包装层、补丁清单、补丁与回读页面一起恢复，并从干净的固定依赖重建。7354 仍有已知的端口误报问题。物理设备的 VPN 路由、外部可达性、握手兼容性、换网与长时间运行没有通过本机测试代替验收。
