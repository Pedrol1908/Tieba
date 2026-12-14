#!/usr/bin/env python3
"""Check the arm64 device executable and the exact embedded protocol table without Xcode."""
from pathlib import Path
import hashlib, json, plistlib, re, struct, sys, zipfile

root = Path(__file__).resolve().parents[1]
ipa = Path(sys.argv[1]) if len(sys.argv)>1 else root/'build/Tieba-unsigned.ipa'
digest = hashlib.sha256(ipa.read_bytes()).hexdigest()
assert digest == (ipa.parent/'SHA256SUMS').read_text().split()[0].lower(), 'digest mismatch'
with zipfile.ZipFile(ipa) as z:
    assert z.testzip() is None
    prefix = 'Payload/Tieba.app/'
    names = z.namelist()
    assert len(names) == len(set(names)), 'duplicate archive entry'
    assert all(f.startswith('Payload/') and '..' not in f.split('/') and '\\' not in f for f in names)
    assert not any('_CodeSignature' in f.split('/') or f.lower().endswith(
        ('.mobileprovision','.p12','.pfx','.p8','.cer','.pem')) for f in names), 'unexpected signing files'
    info = plistlib.loads(z.read(prefix+'Info.plist'))
    assert info['CFBundleIdentifier']=='io.github.pedrol1908.tieba'
    assert info['CFBundleExecutable']=='Tieba'
    assert set(info['UIDeviceFamily']) == {1, 2} and info['CFBundleSupportedPlatforms'] == ['iPhoneOS']
    assert str(info['CFBundleVersion']).isdecimal() and int(info['CFBundleVersion']) > 0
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
    assert 'fetch' in info['UIBackgroundModes']
    assert info['NSPhotoLibraryAddUsageDescription'].strip()
    assert not info.get('NSAppTransportSecurity',{}).get('NSAllowsArbitraryLoads',False)
    assert info['DTPlatformName']=='iphoneos' and info['MinimumOSVersion']=='27.0'
    assert int(info['DTSDKName'].removeprefix('iphoneos').split('.')[0])>=27
    for f in ['Schema.json','Emotes.json','LICENSE']:
        assert z.read(prefix+f).replace(b'\r\n',b'\n') == (root/('iOS/'+f if f.endswith('json') else f)).read_bytes().replace(b'\r\n',b'\n')
    assert z.read(prefix+'Assets.car')
    privacy = plistlib.loads(z.read(prefix+'PrivacyInfo.xcprivacy'))
    assert privacy == plistlib.loads((root/'iOS/PrivacyInfo.xcprivacy').read_bytes()), 'privacy manifest differs'
    assert privacy['NSPrivacyTracking'] is False
    reasons = {entry['NSPrivacyAccessedAPIType']:entry['NSPrivacyAccessedAPITypeReasons']
               for entry in privacy['NSPrivacyAccessedAPITypes']}
    assert reasons == {
        'NSPrivacyAccessedAPICategoryUserDefaults':['CA92.1'],
        'NSPrivacyAccessedAPICategorySystemBootTime':['35F9.1'],
        'NSPrivacyAccessedAPICategoryFileTimestamp':['C617.1'],
    } and len(privacy['NSPrivacyAccessedAPITypes']) == len(reasons)
    print('Verified packaged privacy manifest, photo access purpose, background fetch and network defaults')
    metadata = prefix+'Metadata.appintents/'
    actions = json.loads(z.read(metadata+'extract.actionsdata'))['actions']
    phrases = z.read(metadata+'root.ssu.yaml').decode('utf-8')
    for key, parameter in [('OpenTiebaForum','forum'),('OpenTiebaSection','destination')]:
        intent = actions[key]
        assert key in phrases and intent['isDiscoverable'], key
        assert any(p['name']==parameter and not p['isOptional'] for p in intent['parameters']), key
    print('Verified forum and section App Intents with required parameters')
    data = z.read(prefix+'Tieba')
    for forbidden in [b'TIEBA_PREVIEW',b'fixture-only',b'FixtureServer',b'OfflineRequests',b'wallpaper.fixture',b'collapsed-gallery',
                  b'forum-fixture',b'ForumControlsPreview',b'like-fixture',b'ThreadLikePreview',b'like.fixture.reload',
                  b'following-fixture',b'fixture-next','关注动态测试帖'.encode(),
                  '载入裁切样图'.encode(),'本地图片预览'.encode()]:
        assert forbidden not in data, 'debug/test component in release binary'
    magic,arch,subtype,kind,ncmds = struct.unpack_from('<5I',data)
    assert magic==0xfeedfacf and arch==0x0100000c and kind==2
    assert (z.getinfo(prefix+'Tieba').external_attr>>16)&0o111
    pos=32
    found=False
    for _ in range(ncmds):
        cmd,size=struct.unpack_from('<II',data,pos)
        assert 8<=size<=len(data)-pos
        assert cmd != 0x1d, 'LC_CODE_SIGNATURE found in the unsigned device binary'
        if cmd==0x32:
            platform,minimum,sdk=struct.unpack_from('<3I',data,pos+8)
            assert platform==2 and minimum==27<<16 and sdk>=minimum
            found=True
        pos+=size
    assert found and pos == 32 + struct.unpack_from('<I',data,20)[0]
    print('Device arm64',info['DTSDKName'],'min',info['MinimumOSVersion'],'version',info['CFBundleShortVersionString'],'build',info['CFBundleVersion'])
    print('Verified resources, Mach-O, archive, executable mode and SHA256:',digest)
