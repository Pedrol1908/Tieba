"""Bundle the upstream default names and original drawable bytes in their original order."""
import base64, json, re
from pathlib import Path
root = Path(__file__).resolve().parents[1]
android = root / 'app/src/main'
source = (android / 'java/com/huanchengfly/tieba/post/utils/EmoticonManager.kt').read_text(encoding='utf8')
names = {k:v for v,k in re.findall(r'"([^"]+)" to "(image_emoticon\d+)"',source)}
ids = [n for a,b in re.findall(r'for \(i in (\d+)\.\.(\d+)\)',source) for n in range(int(a),int(b)+1)]
assert len(ids) == len(set(ids)) and ids and names['image_emoticon25'] == '滑稽'
items = []
for n in ids:
    key = f'image_emoticon{n}'
    row = {'id':key,'name':names.get(key,'')}
    path = android/'res/drawable'/f'{key}.webp'
    if path.is_file():
        row['data'] = base64.b64encode(path.read_bytes()).decode()
    items.append(row)
(root/'iOS/Emotes.json').write_bytes((json.dumps(items,ensure_ascii=False,separators=(',',':'))+'\n').encode())
print(len(items),'catalog IDs,',len(names),'default labels,',sum('data' in item for item in items),'bundled WebPs')
