"""Compare upstream inventories and the iOS port table. This does not imply functional parity."""
from pathlib import Path
from xml.etree import ElementTree as ET
from collections import Counter
import base64, json, re

root = Path(__file__).resolve().parents[1]
android = root/'app/src/main'
base = android/'java/com/huanchengfly/tieba/post'
ios = root/'iOS'
report = (root/'PORTING.md').read_text(encoding='utf8')
pages_and_calls, component_table = report.split('## AndroidManifest.xml 入口')
page_table, calls_table = pages_and_calls.split('## Protobuf 接口使用情况')
pages = {p.relative_to(base/'ui/page').as_posix().removesuffix('Page.kt')
         for p in (base/'ui/page').rglob('*Page.kt')}
covered = []
for row in page_table.splitlines():
    if not row.startswith('| ') or '.swift' not in row:
        continue
    keys, files = [x.strip().split(', ') for x in row.split('|')[1:3]]
    covered.extend(keys)
    for name in files:
        assert (ios/name).is_file(), name
assert Counter(covered) == Counter(pages), (pages-set(covered), set(covered)-pages, len(covered))

manifest = ET.parse(android/'AndroidManifest.xml').find('application')
names = [node.attrib['{http://schemas.android.com/apk/res/android}name'] for node in manifest
         if node.tag in {'activity', 'activity-alias', 'provider', 'receiver', 'service'}]
documented = []
for row in component_table.splitlines():
    if row.startswith(('| .', '| androidx.', '| com.')):
        documented.extend(row.split('|')[1].strip().split(', '))
assert Counter(names) == Counter(documented), (set(names)-set(documented), set(documented)-set(names))

data = json.loads((ios/'Schema.json').read_bytes())
routes = data['routes']
documented_calls = []
for row in calls_table.splitlines():
    if re.match(r'^\| [A-Z]',row):
        documented_calls.extend(row.split('|')[1].strip().split(', '))
assert Counter(documented_calls) == Counter(routes.keys()), set(routes)^set(documented_calls)
spec = (base/'api/retrofit/interfaces/OfficialProtobufTiebaApi.kt').read_text(encoding='utf8')
assert {x['path'] for x in routes.values()} == set(re.findall(r'@POST\("([^"]+)"',spec))
for endpoint in routes.values():
    for key in ('request','response'):
        assert endpoint[key] in data['messages'], endpoint
for name, fields in data['messages'].items():
    assert len({f['name'] for f in fields}) == len({f['id'] for f in fields}) == len(fields), name
    for field in fields:
        assert field['kind'] in data['messages'] or field['kind'] in {
            'string','double','bool','int32','int64','uint32','uint64'
        }, (name,field)
app_version = re.search(r'(?m)^versionName=(\S+)',(root/'application.properties').read_text())[1]
ios_version = re.search(r'(?m)^MARKETING_VERSION\s*=\s*(\S+)',(root/'Tieba.xcconfig').read_text())[1]
assert app_version == ios_version, (app_version,ios_version)
emotes = json.loads((ios/'Emotes.json').read_bytes())
assert len({row['id'] for row in emotes}) == len(emotes)
for row in emotes:
    source = android/'res/drawable'/(row['id']+'.webp')
    assert source.is_file() == ('data' in row), row['id']
    if source.is_file():
        assert base64.b64decode(row['data'],validate=True) == source.read_bytes(), row['id']
print('Inventory:',app_version,len(pages),'Android pages,',len(names),'manifest entries,',
      len(routes),'RPCs,',len(data['messages']),'message definitions,',len(emotes),'emote IDs')
