"""Extract editable fields from the pinned Mihomo decoders. Run from repo root."""
from collections import defaultdict
from pathlib import Path
import re
import sys

ROOT = Path('core/Clash.Meta')
SCHEMA = defaultdict(dict)
ITEMS = {}
DECLARATIONS = defaultdict(set)
VARIANTS = defaultdict(dict)


def merge(table, key, kind):
    table[key] = kind if table.get(key, kind) == kind else 'any'


def decoder_types(file):
    source = (ROOT / file).read_text()
    # A switch may still mention a removed protocol (e.g. relay) to reject it.
    # Offer only cases that actually instantiate the decoder option.
    cases = re.findall(r'^\tcase "([^"]+)":\s+\w+ := &?(?:\w+\.)?(?:Default)?(\w+Option)[{(]', source, re.M)
    assert len(cases) == len(re.findall(r'^\tcase ', source, re.M)) - int('outboundgroup' in file), file
    return dict(cases)


def fields(folder, tag, target, roots, variants=None):
    structs = {}
    names = {}
    aliases = {}
    for file in sorted((ROOT / folder).glob('*.go')):
        if file.name.endswith(('_test.go', '_stub.go')):
            continue
        source = file.read_text()
        aliases.update(re.findall(r'^type (\w+) (\[\]\w+)$', source, re.M))
        for name, block in re.findall(r'^type (\w+) struct \{(.*?)^}', source, re.M | re.S):
            rows = []
            for line in block.splitlines():
                match = re.match(r'^\s*\w+\s+(.+?)\s+`[^`]*?\b' + tag + r':"([^",]*)', line)
                if match and match[2] not in ('', '-'):
                    rows.append((match[2], match[1].lstrip('*')))
                    names[name, match[2]] = line.split()[0]
                elif embedded := re.fullmatch(r'\s*\*?(\w+Option)\s*', line):
                    rows.append((None, embedded[1]))
            structs[name] = rows
        for name in re.findall(r'^type (\w+) struct\{\}', source, re.M):
            structs[name] = []

    def kind(tp):
        if tp.startswith('[]'):
            return 'list'
        if tp.startswith('map[') or 'OrderedMap' in tp or tp in structs:
            return 'map'
        if tp == 'bool':
            return 'bool'
        if re.match(r'^u?int\d*$', tp):
            return 'int'
        if tp.startswith('float'):
            return 'number'
        if tp in ('any', 'interface{}'):
            return 'any'
        return 'string'

    def visit(name, path, variant, seen=()):
        if name in seen or name not in structs:
            return
        for key, tp in structs[name]:
            if not key:
                visit(tp, path, variant, (*seen, name))
                continue
            tp = aliases.get(tp, tp)
            merge(SCHEMA[path], key, kind(tp))
            if variant is not None:
                variant[path][key] = kind(tp)
            child = '/'.join(filter(None, (path, key)))
            DECLARATIONS[child].add(f'{folder}.{name}.{names[name, key]}')
            if 'OrderedMap' in tp:
                tp = 'map[string]any'
            while tp.startswith(('[]', 'map[string]')):
                tp = tp[2:] if tp.startswith('[]') else tp[len('map[string]'):]
                tp = tp.lstrip('*')
                merge(ITEMS, child, kind(tp))
                parent = child
                child += '/*'
                DECLARATIONS[child].update(DECLARATIONS[parent])
            visit(tp, child, variant, (*seen, name))

    for name in roots:
        assert name in structs, name
        visit(name, target, None)
    for protocol, name in (variants or {}).items():
        assert name in structs, name
        variant = defaultdict(dict)
        if tag != 'obfs':
            variant[target]['type'] = SCHEMA[target]['type'] = 'string'
        if tag == 'proxy':
            variant[target]['smux'] = SCHEMA[target]['smux'] = 'map'
        for option in [*roots, name]:
            visit(option, target, variant)
        for path, options in variant.items():
            VARIANTS[path][protocol] = options


fields('config', 'yaml', '', ['RawConfig'])
fields('listener/config', 'yaml', 'tunnels/*', ['tunnel'])
ITEMS['tunnels'] = 'map'  # The decoder also accepts a compact string.
fields('adapter/provider', 'provider', 'proxy-providers/*', ['proxyProviderSchema'])
fields('rules/provider', 'provider', 'rule-providers/*', ['ruleProviderSchema'])
fields('adapter/outboundgroup', 'group', 'proxy-groups/*', ['GroupCommonOption'],
       decoder_types('adapter/outboundgroup/parser.go'))
fields('adapter/outbound', 'proxy', 'proxies/*', [], decoder_types('adapter/parser.go'))
fields('adapter/outbound', 'proxy', 'proxies/*/smux', ['SingMuxOption'])
fields('adapter/outbound', 'obfs', 'proxies/*/plugin-opts', [], {
    'obfs': 'simpleObfsOption', 'v2ray-plugin': 'v2rayObfsOption', 'gost-plugin': 'gostObfsOption',
    'shadow-tls': 'shadowTLSOption', 'restls': 'restlsOption', 'jls': 'jlsOption', 'kcptun': 'kcpTunOption',
})
fields('adapter/outbound', 'obfs', 'proxies/*/obfs-opts', [
    'simpleObfsOption', 'jlsOption', 'restlsOption', 'shadowTLSOption',
])
fields('listener/inbound', 'obfs', 'listeners/*/obfs-opts', ['SnellObfsOption'])
ITEMS['proxy-providers/*/override/override-expr'] = 'string'  # Custom text decoder.
fields('listener/inbound', 'inbound', 'listeners/*', [], decoder_types('listener/parse.go'))
# A generic map decoded by a second parser is a structured object, not a
# collection of anonymous child values. Inline provider payloads reuse proxies.
for path in [*SCHEMA, 'proxy-providers/*/payload/*']:
    ITEMS.pop(path, None)
assert len(SCHEMA['']) >= 60 and len(SCHEMA['proxies/*']) > 70
assert len(VARIANTS['proxies/*']) >= 28 and len(VARIANTS['listeners/*']) >= 20
assert len(VARIANTS['proxy-groups/*']) == 4
rules = [rule for case in re.findall(r'^\tcase ([^:]+):', (ROOT / 'rules/parser.go').read_text(), re.M)
         for rule in re.findall(r'"([A-Z0-9-]+)"', case)]


def dart_entry(name, value, indent='  '):
    prefix = f"{indent}'{name}': "
    if isinstance(value, str):
        entry = f"{prefix}'{value}',"
        if len(entry) > 80:
            return [prefix.rstrip(), f"{indent}    '{value}',"]
        return [entry]
    inline = f"{prefix}{value},"
    if len(inline) <= 80:
        return [inline]
    return [prefix + '{', *(f"{indent}  '{k}': '{v}'," for k, v in value.items()), indent + '},']


out = ['// Generated by tool/runtime_schema.py from the pinned Mihomo module.',
       'const runtimeSchema = <String, Map<String, String>>{']
for path, values in sorted(SCHEMA.items()):
    out.extend(dart_entry(path, dict(sorted(values.items()))))
out.extend(['};', '', 'const runtimeItemTypes = <String, String>{'])
for path, kind in sorted(ITEMS.items()):
    out.extend(dart_entry(path, kind))
out.extend(['};', '', 'const runtimeProtocolFields = <String, Map<String, Map<String, String>>>{'])
for path, variants in sorted(VARIANTS.items()):
    if all(options == SCHEMA[path] for options in variants.values()):
        continue
    out.append(f"  '{path}': {{")
    for protocol, options in variants.items():
        out.extend(dart_entry(protocol, options, '    '))
    out.append('  },')
out.extend(['};', '', 'const runtimeRuleTypes = <String>['])
out.extend(f"  '{rule}'," for rule in rules)
out.append('];\n')
file = Path('lib/services/mihomo_config/runtime_schema.dart')
result = '\n'.join(out)
if '--check' in sys.argv:
    assert result == file.read_text(), 'Mihomo field inventory changed'
else:
    file.write_text(result)
print(len(SCHEMA['']), 'root keys;', len(SCHEMA), 'paths;', sum(map(len, SCHEMA.values())), 'suggestions')
