# 새 버전 내기:  python3 tools/make_version.py 3.2.1 "바뀐 내용"
#  - windows/Omoki.ps1 의 $AppVersion, mac/VERSION 을 이 버전으로 맞추고
#  - 모든 파일의 지문(sha256)을 version.json 에 적어요
import hashlib, json, os, re, sys
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ver = sys.argv[1]; notes = sys.argv[2] if len(sys.argv) > 2 else ''

ps = os.path.join(root, 'windows', 'Omoki.ps1')
b = open(ps, 'rb').read()
b = re.sub(rb"\$AppVersion = '[^']*'", ("$AppVersion = '%s'" % ver).encode(), b, count=1)
open(ps, 'wb').write(b)
open(os.path.join(root, 'mac', 'VERSION'), 'w').write(ver + '\n')
shell = int(re.search(r'static let shellVersion = (\d+)', open(os.path.join(root, 'mac', 'src', 'Updater.swift'), encoding='utf-8').read()).group(1))

def listing(base, skip=()):
    out = []
    for d, dirs, fs in os.walk(base):
        dirs[:] = [x for x in dirs if x not in skip]
        for f in fs:
            p = os.path.join(d, f)
            out.append({'path': os.path.relpath(p, base).replace(os.sep, '/'), 'sha256': hashlib.sha256(open(p, 'rb').read()).hexdigest()})
    return sorted(out, key=lambda x: x['path'])

win = listing(os.path.join(root, 'windows'))
mac_res = listing(os.path.join(root, 'mac', 'res'), skip=('Omoki.iconset',))
mac_src = listing(os.path.join(root, 'mac'), skip=('build',))
out = {'version': ver, 'notes': notes,
       'windows': {'files': win},
       'mac': {'version': ver, 'shell': shell, 'res': mac_res, 'src': mac_src}}
open(os.path.join(root, 'version.json'), 'w', encoding='utf-8').write(json.dumps(out, ensure_ascii=False, indent=1))
print('windows', len(win), '/ mac res', len(mac_res), '/ mac src', len(mac_src), '/ shell', shell)
