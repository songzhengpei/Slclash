"""Generate a static evidence index for the pinned core, from the app root."""
from pathlib import Path
import sys, csv, json, runpy, io
from collections import Counter
check = '--check' in sys.argv
sys.argv.append('--check')
schema = runpy.run_path('tool/runtime_schema.py')
declarations = schema['DECLARATIONS']
sites = json.load(sys.stdin)
base = Path('docs/runtime-audit')
evidence = {
    'dns hosts sniffer ipv6 tun': ('D1', '只在对应解析、嗅探或虚拟网卡路径使用'),
    'proxies proxy-groups proxy-providers rule-providers rules sub-rules': ('D2', '取决于协议、提供方装载及实际规则命中'),
    'port mixed-port redir-port socks-port tproxy-port listeners tunnels tuic-server ss-config vmess-config allow-lan bind-address authentication skip-auth-prefixes lan-allowed-ips lan-disallowed-ips inbound-tfo inbound-mptcp': ('D3','声明和实际绑定分别核对，未测对外可达'),
    'external-controller external-controller-cors external-controller-tls external-controller-pipe external-controller-unix external-controller-routing-mark secret external-doh-server external-ui external-ui-name external-ui-url tls': ('D3','控制器、证书及界面受平台和监听保护限制'),
    'disable-keep-alive keep-alive-idle keep-alive-interval tcp-concurrent unified-delay interface-name routing-mark':('D4','作用于新连接，依赖平台与网络'),
    'geodata-loader geodata-mode geosite-matcher geox-url global-ua etag-support':('D4','仅在对应资源加载、请求或更新时使用'),
    'geo-auto-update geo-update-interval': ('D4','内核保留设置，Android 不注册命令行定时器，应用资源检查另行设置'),
    'ntp': ('D4','正间隔且已启用才启动。收到响应与系统写入分别核实'),
    'experimental profile': ('D4','依赖功能开关及后续同步或缓存操作'),
    'log-level mode find-process-mode': ('D4','运行时仍可能被后续切换'),
    'clash-for-android': ('D4','兼容保留，当前 Android 客户端不使用该区块'),
    'iptables': ('D4','仅 Linux，Android 不执行'),
    'global-client-fingerprint': ('D4','内核已移除，仅记录诊断，请改节点字段'),
}
groups={key:(group,desc) for roots,(group,desc) in evidence.items() for key in roots.split()}
assert set(groups)==set(schema['SCHEMA']['']),set(groups)^set(schema['SCHEMA'][''])
special={
 'proxies/*/type':'adapter/parser.go@ParseProxy',
 'listeners/*/type':'listener/parse.go@ParseListener',
 'proxy-groups/*/type':'adapter/outboundgroup/parser.go@ParseProxyGroup',
 'proxies/*/smux':'adapter/parser.go@ParseProxy',
}
buf=io.StringIO()
writer=csv.writer(buf,delimiter='\t',lineterminator='\n')
writer.writerow(['路径','分组','解码声明（包.类型.字段）','同类型字段访问或分派入口','静态证据','适用限制','协议','默认','控件','证据上限'])
totals=Counter()
with (base/'field-inventory.tsv').open() as stream:
    for row in list(csv.reader(stream,delimiter='\t'))[1:]:
        path,kind,control,default,policy,level,protocol=row
        root=path.split('/')[0]
        group,desc=groups[root]
        keys=sorted(declarations.get(path,[]))
        if path.startswith('tunnels/*/'):
            keys=[k.replace('.tunnel.', '.Tunnel.') for k in keys]
        hits=[]
        for k in keys:
            refs=sites.get(k,[])
            if refs:
                hits.append(refs[0])
        if path in special:
            hits.append(special[path])
        category=('平台不适用' if root in {'clash-for-android','iptables','global-client-fingerprint'} else
                  '类型访问' if hits and keys else '分派' if hits else '仅声明' if keys else '动态项')
        if category in ('类型访问','仅声明') and path.endswith('/*'):
            category = '容器访问' if hits else '容器声明'
        if '托管' in control or '托管' in policy:
            desc='应用或平台管理，订阅原文保留'
        totals[category]+=1
        writer.writerow((path,group,';'.join(keys) or '—',';'.join(sorted(set(hits))) or '—',category,desc,protocol,default,control,level))
out=base/'after-7350'/'consumers.tsv'
if check:
    assert out.read_text()==buf.getvalue(), 'stale consumer evidence'
else:
    out.write_text(buf.getvalue())
print(totals)
