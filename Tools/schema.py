"""Compile the exact Android Wire schemas into a read-only table for the iOS codec."""
import json, re, pathlib, tempfile, os
from grpc_tools import protoc
from google.protobuf import descriptor_pb2 as descriptor

root = pathlib.Path(__file__).resolve().parents[1]
src = root / 'app/src/main'
os.chdir(src / 'protos')
files = sorted(x.as_posix() for x in pathlib.Path('.').rglob('*.proto'))
table = {}
with tempfile.TemporaryDirectory() as tmp:
    path = pathlib.Path(tmp) / 'tieba.pb'
    if protoc.main(['protoc', '-I.', '--descriptor_set_out='+str(path)] + files):
        raise SystemExit(1)
    for file in descriptor.FileDescriptorSet.FromString(path.read_bytes()).file:
        for msg in file.message_type:
            fields = []
            for f in sorted(msg.field, key=lambda x: x.number):
                kind = f.type_name.lstrip('.') or f.Type.Name(f.type)[5:].lower()
                fields.append(dict(id=f.number, name=f.name, kind=kind, many=f.label==3))
            table['.'.join(part for part in (file.package, msg.name) if part)] = fields
interface = (src / 'java/com/huanchengfly/tieba/post/api/retrofit/interfaces/OfficialProtobufTiebaApi.kt').read_text(encoding='utf8')
endpoints = {}
for path, response in re.findall(r'@POST\("([^"]+)"\)[^@]*?fun\s+\w+\([^)]*(?:\)[^)]*)?\): Flow<(\w+)>',interface):
    name = re.sub('Re[s]?ponse$', '',response)
    request = next(k for k in table if k.endswith('.'+name+'Request'))
    result = next(k for k in table if k.endswith('.'+response))
    endpoints[name] = dict(path=path, request=request, response=result)
assert len(endpoints)==interface.count('@POST'), endpoints.keys()
out = root/'iOS/Schema.json'
out.parent.mkdir(exist_ok=True)
out.write_bytes((json.dumps(dict(messages=table, routes=endpoints),sort_keys=True,separators=(',',':'))+'\n').encode())
print(len(files),'files,',len(table),'messages,',len(endpoints),'RPCs')
