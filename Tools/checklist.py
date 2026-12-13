"""Build a standalone offline acceptance form matching an unsigned IPA and CHECKLIST.md."""
import argparse
import hashlib
import plistlib
import re
import zipfile
from html import escape
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def render(ipa: Path, source: str) -> str:
    with zipfile.ZipFile(ipa) as package:
        info = plistlib.loads(package.read('Payload/Tieba.app/Info.plist'))
    build, version = str(info['CFBundleVersion']), info['CFBundleShortVersionString']
    digest = hashlib.sha256(ipa.read_bytes()).hexdigest()
    size = f'{ipa.stat().st_size:,}'
    if not (build.isdecimal() and re.fullmatch(r'\d+\.\d+\.\d+', version)):
        raise ValueError("Unexpected version")
    for marker in (f'第 {build} 版', f'ios-v{version}-{build}/Tieba-unsigned.ipa', size, digest):
        if marker not in source:
            raise ValueError(f'Checklist and IPA do not match at {marker}')

    sections, count = [], 0
    for section in source.split('\n## ')[1:]:
        title, _, body = section.strip().partition('\n')
        if '- [ ]' not in body:
            continue
        lead = escape(body.split('- [ ]', 1)[0].strip())
        cards = []
        for num, name, detail in re.findall(r'^- \[ \] \*\*(\d+) (.*?)\*\*。(.*)$', body, re.M):
            count += 1
            if num != f'{count:02d}':
                raise ValueError(f'Expected item {count}, got {num}')
            detail = escape(detail).replace(chr(96), '')
            actions = ''.join(f'<button data-value="{s}" aria-pressed="false">{s}</button>'
                              for s in ('通过', '异常', '跳过'))
            cards.append(f'<article data-n="{num}"><h3><small>{num}</small>{escape(name)}</h3>'
                         f'<p>{detail}</p><div class="actions">{actions}</div>'
                         f'<textarea rows="2" placeholder="记录步骤、实际结果和复现次数" '
                         f'aria-label="{num} 问题记录"></textarea></article>')
        sections.append(f'<section><h2>{escape(title)}</h2><p>{lead}</p>{"".join(cards)}</section>')
    if count == 0 or count != source.count('- [ ]'):
        raise ValueError('Missing or unrecognized checklist items')
    fields = dict(BUILD=build, VERSION=version, SIZE=size, HASH=digest, TOTAL=str(count),
                  ITEMS='\n'.join(sections))
    page = Path(__file__).with_suffix('.html').read_text(encoding='utf-8')
    return re.sub(r'@@([A-Z]+)@@', lambda m: fields[m[1]], page)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('ipa', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    content = render(args.ipa, (ROOT/'CHECKLIST.md').read_text(encoding='utf-8'))
    if args.output.exists() and args.output.read_text(encoding='utf-8') != content:
        raise FileExistsError(f'Another checklist already exists at {args.output}')
    args.output.write_bytes(content.encode('utf-8'))
    print('Offline checklist:', content.count('<article '), 'items,', args.output)


if __name__ == '__main__':
    main()
