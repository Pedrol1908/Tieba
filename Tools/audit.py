"""Compare upstream inventories and the iOS port table. This does not imply functional parity."""
from pathlib import Path
from xml.etree import ElementTree as ET
from collections import Counter
from urllib.parse import urlsplit
import base64, json, re, struct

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
swift = '\n'.join(p.read_text(encoding='utf8') for p in ios.glob('*.swift'))
direct = set(re.findall(r'\brpc\("(\w+)"',swift))
details = (ios/'ForumTools.swift').read_text(encoding='utf8')
assert 'rpc(calls[index]' in details
dynamic = set(re.findall(r'"(\w+)"',re.search(r'let calls = \[([^\]]+)\]',details)[1]))
used = direct | dynamic
retained = {'ForumGuide','ForumRecommend','GetHistoryForum','GetUserByTiebaUid'}
assert set(routes) == used | retained and not used & retained, set(routes)^used
read_rpcs = set(re.findall(r'"(\w+)"',re.search(r'let readRPCs: Set<String> = \[(.*?)\]',swift,re.S)[1]))
assert set(routes)-read_rpcs == {'AddPost','AddPollPost'} and read_rpcs <= set(routes)
print('Swift RPC call sites:',len(direct),'named,',len(dynamic),'via forum details,',len(retained),'definitions only')

# Preferences can be read through a Kotlin property or directly through a
# string key. Keep both inventories separate from the page count.
preferences = (base/'utils/AppPreferencesUtils.kt').read_text(encoding='utf8')
declarations = re.findall(r'(?ms)^    var (\w+) by DataStoreDelegates\.\w+\((.*?)\)', preferences)
keys = {}
icon_source = (base/'utils/AppIconUtil.kt').read_text(encoding='utf8')
for prop, args in declarations:
    literal = re.search(r'\bkey\s*=\s*"([^"]+)"',args)
    if 'AppIconUtil.PREF_KEY_APP_ICON' in args:
        key = re.search(r'PREF_KEY_APP_ICON\s*=\s*"([^"]+)"',icon_source)[1]
    else:
        key = literal[1] if literal else prop
    assert key not in keys, (key, prop)
    keys[key] = prop
assert len(keys) == len(re.findall(r'(?m)^    var \w+ by DataStoreDelegates\.', preferences))
setting_keys = set()
for page in (base/'ui/page/settings').rglob('*.kt'):
    source = re.sub(r'(?m)^\s*//.*$', '', page.read_text(encoding='utf8'))
    setting_keys.update(re.findall(r'\bkey\s*=\s*(?:\w+PreferencesKey\(\s*)?"(\w+)"',source))
assert setting_keys - keys.keys() == {'switch_account'}, setting_keys - keys.keys()
assert 'func switchTo(' in (ios/'App.swift').read_text(encoding='utf8')
preference_report = (root/'PREFERENCES.md').read_text(encoding='utf8')
inventory = []
classifications = Counter()
unresolved = set()
for row in preference_report.splitlines():
    if not row.startswith('| `'):
        continue
    prop, status, location, detail = (field.strip() for field in row.split('|')[1:5])
    inventory.append(prop.strip('`'))
    assert status in ('对应','系统','待核') and detail, row
    classifications[status] += 1
    if status == '待核':
        assert location == '—', row
        unresolved.add(inventory[-1])
        continue
    name, symbol = re.fullmatch(r'\[(\w+\.swift)\]\(iOS/\1\) · `(\w+)`',location).groups()
    assert re.search(r'\b'+re.escape(symbol)+r'\b',(ios/name).read_text(encoding='utf8')), row
assert Counter(inventory) == Counter(keys.values()), (set(keys.values())-set(inventory),set(inventory)-set(keys.values()))
for status, n in classifications.items():
    assert f'**{status}** {n} 项' in preference_report, status
# Search for legacy properties, including direct key and helper usage outside
# their declarations. Flag new callers for review instead of treating every
# preference declaration as a working settings page.
legacy_names = unresolved | {key for key, prop in keys.items() if prop in unresolved}
legacy_names.add('getIntermixedColorBackground')
legacy_pattern = re.compile(r'\b(?:'+'|'.join(map(re.escape, sorted(legacy_names)))+r')\b')
mentions = Counter()
for path in android.rglob('*'):
    if path.suffix not in {'.kt','.java','.xml'} or path == base/'utils/AppPreferencesUtils.kt':
        continue
    source = re.sub(r'(?m)^[ \t]*//.*$', '', path.read_text(encoding='utf8'))
    for name in legacy_pattern.findall(source):
        mentions[path.relative_to(base).as_posix() if base in path.parents else str(path),name] += 1
assert mentions == {('utils/utils.kt','getIntermixedColorBackground'):1,
                    ('utils/utils.kt','listItemsBackgroundIntermixed'):1}, mentions
print('Preferences:',len(inventory),'delegates,',len(setting_keys),'literal settings keys,',dict(classifications))
# Compare path literals alone, not query strings, dynamic URLs, parameters or server responses.
requests=set()
for source in (base/'api/retrofit/interfaces').glob('*.kt'):
    if source.name == 'OfficialProtobufTiebaApi.kt':
        continue
    for url in re.findall(r'@(?:GET|POST)\("([^"]+)"\)',source.read_text(encoding='utf8')):
        requests.add(urlsplit(url).path)
form_paths=set()
for line in swift.splitlines():
    if re.search(r'\b(?:form|web|uploadPart)\(|\bpath = "/c/',line):
        form_paths.update(p for p in re.findall(r'"(/(?:c|mo|dc)/[^"]+)"',line) if not p.endswith('/'))
msg=re.search(r'let path = kind == 0 \? "(\w+)" : "(\w+)"',swift)
assert msg and 'form("/c/u/feed/"+path,' in swift
form_paths.update('/c/u/feed/'+name for name in msg.groups())
pbroutes={urlsplit(routes[name]['path']).path for name in used}
nonproto=requests&form_paths
protobuf=(requests-form_paths)&pbroutes
wallpapers=(ios/'Wallpapers.swift').read_text(encoding='utf8')
directory=re.search(r'static let endpoint = URL\(string:"(https://[^"]+)"\)',wallpapers)[1]
assert directory == 'https://pages.huanchengfly.top/TiebaLite/wallpapers.json'
static_files={urlsplit(directory).path}
assert static_files <= requests-form_paths-pbroutes and 'read(WallpaperCatalog.endpoint,catalog:true)' in wallpapers
other=requests-form_paths-pbroutes-static_files
exceptions=component_table.split('## 其他固定接口的差异')[1].split('\n## ')[0]
listed=re.findall(r'`(/[^` ]+)`',exceptions)
assert Counter(listed) == Counter(other), (other-set(listed),set(listed)-other)
assert form_paths-requests == {'/dc/common/tbs'}
print('Non-protobuf Android GET/POST paths:',len(requests),'unique,',len(nonproto),'form/web,',
      len(protobuf),'used via protobuf,',len(static_files),'static directory,',len(other),'different or unused')
# Check direct references to the remaining endpoints and MixedTiebaApiImpl wrappers.
# A source scan cannot rule out reflection, external plugins or dynamic dispatch.
legacy = {}
for path in (base/'api/retrofit/interfaces').glob('*.kt'):
    if path.name == 'OfficialProtobufTiebaApi.kt':
        continue
    for url,method in re.findall(r'@(?:GET|POST)\("([^"]+)"\)(?:(?!@(?:GET|POST)\b).)*?\bfun\s+(\w+)\s*\(',
                                 path.read_text(encoding='utf8'),re.S):
        endpoint = urlsplit(url).path
        if endpoint in other:
            legacy.setdefault(endpoint,set()).add(method)
assert set(legacy)==other, set(legacy)^other
mixed=(base/'api/interfaces/impls/MixedTiebaApiImpl.kt').read_text(encoding='utf8')
wrappers={name for name in re.findall(r'\boverride fun (\w+)\(',mixed)
          if name in {'webForumPage','webForumPageAsync','forumHomeAsync','forumGuideNewFlow',
                      'forumRecommendNewFlow','getHistoryForumFlow','getUserByTiebaUidFlow'}}
assert len(wrappers)==7, wrappers
watched=set.union(*legacy.values()) | wrappers | {'allForumGuideFlow','forumGuideFlow','unfavolike'}
hits={}
for path in (android/'java').rglob('*'):
    if path.suffix not in {'.kt','.java'} or (base/'api/interfaces') in path.parents or (base/'api/retrofit/interfaces') in path.parents:
        continue
    source=path.read_text(encoding='utf8')
    for name in watched.intersection(re.findall(r'\b(\w+)\s*\(',source)):
        hits.setdefault(name,set()).add(path.name)
assert hits == {'unlikeForumFlow':{'HomeViewModel.kt','ForumViewModel.kt'},
                'allForumGuideFlow':{'HomeViewModel.kt','OKSigner.kt'}}, hits
def implementation(name):
    return mixed.split('override fun '+name+'(',1)[1].split('override fun ',1)[0]
assert 'OFFICIAL_TIEBA_API.unfavolike(' in implementation('unlikeForumFlow')
assert 'OFFICIAL_TIEBA_API.forumGuideFlow(' in implementation('forumGuideFlow')
assert 'forumGuideFlow(' in implementation('allForumGuideFlow')
assert '"/c/c/forum/unfavolike"' in swift and '"/c/f/forum/forumGuide"' in swift
print('Checked',len(legacy),'other paths and',len(retained),'retained RPCs for direct references outside API definitions')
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
android_palette = (base/'ui/common/theme/compose/TonalPalette.kt').read_text(encoding='utf8')
android_wallpaper=(base/'adapters/TranslucentThemeColorAdapter.java').read_text(encoding='utf8')
presets=re.findall(r'Color.parseColor\("#FF([0-9A-Fa-f]{6})"\)',android_wallpaper)
assert len(presets)==5 and presets==re.findall(r'0x([0-9A-F]{6})',re.search(r'static let presets = \[([^\]]+)\]',wallpapers)[1])
swift_palette = (ios/'ThemePalette.swift').read_text(encoding='utf8')
stops = re.search(r'static let tones = \[([0-9, ]+)\]',swift_palette)[1].replace(' ','').split(',')
swatches = {group + tone for group in ('neutral','neutralVariant','primary','secondary','tertiary') for tone in stops}
assert swatches == set(re.findall(r'val (\w+): Color',android_palette))
arrays = ET.parse(android/'res/values/arrays.xml')
colors = {node.get('name'):node.text[-6:].upper() for node in ET.parse(android/'res/values/colors.xml').findall('color') if node.text}
night = [entry.text for entry in arrays.findall("string-array[@name='dark_theme_values']/item")]
labels = [entry.text for entry in arrays.findall("string-array[@name='dark_theme_names']/item")]
assert night == re.findall(r'= "(\w+_dark)"',swift_palette) and len(night) == len(labels)
for key,label in zip(night,labels):
    surfaces = tuple(colors[f'theme_color_{style}_{key}'] for style in ['background','card'])
    assert f'"{label}"' in swift_palette and '(0x%s,0x%s)' % surfaces in swift_palette, key
icons = re.search(r'(?m)^ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = (.+)',(root/'Tieba.xcconfig').read_text())[1].split()
assert set(icons) == {'Inverted','Themed','Classic'}
for icon in ['AppIcon'] + icons:
    for name,kind,size in [(icon,'appiconset',1024),(icon+'Preview','imageset',192)]:
        folder = ios/'Assets.xcassets'/f'{name}.{kind}'
        filename = json.loads((folder/'Contents.json').read_bytes())['images'][0]['filename']
        png = (folder/filename).read_bytes()
        assert png.startswith(b'\x89PNG\r\n\x1a\n') and struct.unpack_from('>IIBB',png,16) == (size,size,8,2), name
print('Appearance:',len(swatches),'tone names,',len(night),'night palettes,',len(icons),'alternate icons and previews')
emotes = json.loads((ios/'Emotes.json').read_bytes())
assert len({row['id'] for row in emotes}) == len(emotes)
for row in emotes:
    source = android/'res/drawable'/(row['id']+'.webp')
    assert source.is_file() == ('data' in row), row['id']
    if source.is_file():
        assert base64.b64decode(row['data'],validate=True) == source.read_bytes(), row['id']
print('Inventory:',app_version,len(pages),'Android pages,',len(names),'manifest entries,',
      len(routes),'RPCs,',len(data['messages']),'message definitions,',len(emotes),'emote IDs')
