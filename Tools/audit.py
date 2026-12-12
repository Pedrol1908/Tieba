"""Verify inventory coverage; this is not an assertion of functional parity."""
from pathlib import Path
import re,json
root=Path(__file__).resolve().parents[1]
base=root/'app/src/main/java/com/huanchengfly/tieba/post'
pages={p.relative_to(base/'ui/page').as_posix().removesuffix('Page.kt') for p in (base/'ui/page').rglob('*Page.kt')}
covered=set()
for row in (root/'PORTING.md').read_text(encoding='utf8').splitlines():
    if not row.startswith('| ') or '.swift' not in row: continue
    keys,files=[x.strip().split(', ') for x in row.split('|')[1:3]]
    assert not covered.intersection(keys),keys
    covered.update(keys)
    for name in files: assert (root/'iOS'/name).is_file(),name
assert pages==covered,(pages-covered,covered-pages)
data=json.loads((root/'iOS/Schema.json').read_bytes())
routes=data['routes']
spec=(base/'api/retrofit/interfaces/OfficialProtobufTiebaApi.kt').read_text(encoding='utf8')
assert {x['path'] for x in routes.values()}==set(re.findall(r'@POST\("([^"]+)"',spec))
for endpoint in routes.values():
    for key in ('request','response'): assert endpoint[key] in data['messages']
print('Inventory:',len(pages),'Android pages,',len(routes),'RPCs,',len(data['messages']),'message definitions')
