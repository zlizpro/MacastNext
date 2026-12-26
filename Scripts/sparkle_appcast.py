#!/usr/bin/env python3
"""
sparkle_appcast.py — 给幕投（Macast Next）的 Sparkle appcast 生成/插入一个发布条目。

用法：
  env -u PYTHONPATH python3 scripts/sparkle_appcast.py \
      --version 0.1.1 --build 2 \
      --zip ~/dev/messauto-release/Mashang-0.1.1.zip \
      --download-url https://github.com/zlizpro/messauto-next/releases/download/v0.1.1/Mashang-0.1.1.zip \
      --notes "更新内容…" \
      [--min-system 13.0] [--appcast updater/appcast.xml] [--key-file ~/.config/macastnext/sparkle_private_key] [--dry-run]
"""
import argparse
import datetime
import glob
import os
import re
import subprocess
import sys
from email.utils import format_datetime

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_KEY = os.path.expanduser("~/.config/macastnext/sparkle_private_key")


def find_sign_update():
    env = os.environ.get('SPARKLE_SIGN_UPDATE')
    if env and os.path.exists(env):
        return env
    cands = [os.path.join(ROOT, '.build/artifacts/sparkle/Sparkle/bin/sign_update')]
    cands += glob.glob(os.path.join(ROOT, '.build/*/artifacts/sparkle/Sparkle/bin/sign_update'))
    cands += glob.glob(os.path.expanduser('~/dev/eaves-sparrow/.xcodebuild-dd*/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update'))
    for p in cands:
        if os.path.exists(p):
            return p
    out = subprocess.run(['mdfind', '-name', 'sign_update'], capture_output=True, text=True).stdout.splitlines()
    for p in out:
        if p.endswith('/bin/sign_update') or p.endswith('/sign_update'):
            return p
    sys.exit('找不到 Sparkle 的 sign_update（可用环境变量 SPARKLE_SIGN_UPDATE 指定）')


def sign(zip_path, key_file=None):
    tool = find_sign_update()
    cmd = [tool]
    if key_file:
        cmd += ['--ed-key-file', key_file]
    cmd += [zip_path]
    r = subprocess.run(cmd, capture_output=True, text=True)
    out = (r.stdout or '') + (r.stderr or '')
    if r.returncode != 0:
        sys.exit(f'sign_update 失败:\n{out}')
    m = re.search(r'edSignature="([^"]+)"\s+length="(\d+)"', out)
    if not m:
        sys.exit(f'无法解析 sign_update 输出:\n{out}')
    return m.group(1), m.group(2)


def xml_escape(s):
    return (s.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;')
             .replace('"', '&quot;'))


def build_item(version, build, download_url, sig, length, notes, notes_url, min_system):
    pub = format_datetime(datetime.datetime.now().astimezone())
    lines = [
        '        <item>',
        f'            <title>Version {xml_escape(version)}</title>',
        f'            <pubDate>{pub}</pubDate>',
        f'            <sparkle:version>{xml_escape(build)}</sparkle:version>',
        f'            <sparkle:shortVersionString>{xml_escape(version)}</sparkle:shortVersionString>',
        f'            <sparkle:minimumSystemVersion>{xml_escape(min_system)}</sparkle:minimumSystemVersion>',
    ]
    if notes_url:
        lines.append(f'            <sparkle:releaseNotesLink>{xml_escape(notes_url)}</sparkle:releaseNotesLink>')
    if notes:
        lines.append('            <description><![CDATA[' + notes.replace(']]>', ']]]]><![CDATA[>') + ']]></description>')
    lines.append(
        f'            <enclosure url="{xml_escape(download_url)}" sparkle:edSignature="{sig}" '
        f'length="{length}" type="application/octet-stream" />')
    lines.append('        </item>')
    return '\n'.join(lines) + '\n'


def insert_item(appcast_path, item_xml, version):
    s = open(appcast_path, encoding='utf-8').read()
    pattern = re.compile(
        r'[ \t]*<item>.*?<sparkle:shortVersionString>' + re.escape(version) +
        r'</sparkle:shortVersionString>.*?</item>\n?', re.S)
    s = pattern.sub('', s)
    if '<item>' in s:
        idx = s.index('<item>')
        line_start = s.rfind('\n', 0, idx) + 1
        s = s[:line_start] + item_xml + s[line_start:]
    else:
        marker = '    </channel>'
        if marker not in s:
            sys.exit(f'{appcast_path} 里找不到 </channel>')
        s = s.replace(marker, item_xml + marker, 1)
    open(appcast_path, 'w', encoding='utf-8').write(s)
    return s


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--version', required=True)
    ap.add_argument('--build', required=True)
    ap.add_argument('--zip', required=True)
    ap.add_argument('--download-url', required=True)
    ap.add_argument('--notes', default='')
    ap.add_argument('--notes-url', default='')
    ap.add_argument('--min-system', default='13.0')
    ap.add_argument('--appcast', default=os.path.join(ROOT, 'updater', 'appcast-arm64.xml'))
    ap.add_argument('--key-file', default=None)
    ap.add_argument('--dry-run', action='store_true')
    a = ap.parse_args()

    zip_path = os.path.expanduser(a.zip)
    if not os.path.exists(zip_path):
        sys.exit(f'找不到 zip: {zip_path}')
    key_file = a.key_file or (DEFAULT_KEY if os.path.exists(DEFAULT_KEY) else None)
    sig, length = sign(zip_path, key_file)
    print(f'edSignature={sig[:16]}… length={length}')
    item = build_item(a.version, a.build, a.download_url, sig, length, a.notes, a.notes_url, a.min_system)
    if a.dry_run:
        print(item)
        return
    os.makedirs(os.path.dirname(a.appcast), exist_ok=True)
    out = insert_item(a.appcast, item, a.version)
    print(f'已写入 {a.appcast}（{len(out)} 字节）')


if __name__ == '__main__':
    main()
