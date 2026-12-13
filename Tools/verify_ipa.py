#!/usr/bin/env python3
"""Check the arm64 device executable and the exact embedded protocol table without Xcode."""
from pathlib import Path
import hashlib, plistlib, re, struct, sys, zipfile

root = Path(__file__).resolve().parents[1]
ipa = Path(sys.argv[1]) if len(sys.argv)>1 else root/'build/Tieba-unsigned.ipa'
digest = hashlib.sha256(ipa.read_bytes()).hexdigest()
assert digest == (ipa.parent/'SHA256SUMS').read_text().split()[0].lower(), 'digest mismatch'
with zipfile.ZipFile(ipa) as z:
    assert z.testzip() is None
    prefix = 'Payload/Tieba.app/'
    assert all(f.startswith('Payload/') and '..' not in f.split('/') for f in z.namelist())
    assert not any(f.endswith(('.mobileprovision','.p12','_CodeSignature/CodeResources')) for f in z.namelist())
    info = plistlib.loads(z.read(prefix+'Info.plist'))
    assert info['CFBundleIdentifier']=='io.github.pedrol1908.tieba'
    assert info['CFBundleExecutable']=='Tieba'
    for key in ['CFBundleIcons','CFBundleIcons~ipad']:
        icons = info[key]
        assert icons['CFBundlePrimaryIcon']['CFBundleIconName']=='AppIcon'
        alternates = icons.get('CFBundleAlternateIcons',{})
        assert set(alternates) == {'Themed','Inverted','Classic'}, (key,alternates)
    print('Verified primary and alternate icons on iPhone and iPad')
    version=re.search(r'(?m)^MARKETING_VERSION\s*=\s*([.0-9]+)',(root/'Tieba.xcconfig').read_text())[1]
    assert info['CFBundleShortVersionString']==version
    assert {'tieba-lite','tblite'} <= set(info['CFBundleURLTypes'][0]['CFBundleURLSchemes'])
    assert 'io.github.pedrol1908.tieba.refresh' in info['BGTaskSchedulerPermittedIdentifiers']
    assert info['DTPlatformName']=='iphoneos' and info['MinimumOSVersion']=='27.0'
    assert int(info['DTSDKName'].removeprefix('iphoneos').split('.')[0])>=27
    for f in ['Schema.json','Emotes.json','LICENSE']:
        assert z.read(prefix+f).replace(b'\r\n',b'\n') == (root/('iOS/'+f if f.endswith('json') else f)).read_bytes().replace(b'\r\n',b'\n')
    assert z.read(prefix+'Assets.car')
    plistlib.loads(z.read(prefix+'PrivacyInfo.xcprivacy'))
    data = z.read(prefix+'Tieba')
    for forbidden in [b'TIEBA_PREVIEW',b'fixture-only',b'FixtureServer',b'OfflineRequests']:
        assert forbidden not in data, 'debug/test component in release binary'
    magic,arch,subtype,kind,ncmds = struct.unpack_from('<5I',data)
    assert magic==0xfeedfacf and arch==0x0100000c and kind==2
    assert (z.getinfo(prefix+'Tieba').external_attr>>16)&0o111
    pos=32
    found=False
    for _ in range(ncmds):
        cmd,size=struct.unpack_from('<II',data,pos)
        assert 8<=size<=len(data)-pos
        if cmd==0x32:
            platform,minimum,sdk=struct.unpack_from('<3I',data,pos+8)
            assert platform==2 and minimum==27<<16 and sdk>=minimum
            found=True
        pos+=size
    assert found
    print('Device arm64',info['DTSDKName'],'min',info['MinimumOSVersion'],'version',info['CFBundleShortVersionString'],'build',info['CFBundleVersion'])
    print('Verified resources, Mach-O, archive, executable mode and SHA256:',digest)
