# version.json 다시 만들기:  python3 tools/make_version.py 3.2.1 "바뀐 내용"
import hashlib, json, os, sys
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ver = sys.argv[1]; notes = sys.argv[2] if len(sys.argv) > 2 else ''
files = []
win = os.path.join(root, 'windows')
for d, _, fs in os.walk(win):
    for f in sorted(fs):
        p = os.path.join(d, f); rel = os.path.relpath(p, win).replace(os.sep, '/')
        files.append({'path': rel, 'sha256': hashlib.sha256(open(p, 'rb').read()).hexdigest()})
files.sort(key=lambda x: x['path'])
out = {'version': ver, 'notes': notes,
       'windows': {'files': files},
       'mac': {'version': ver, 'download': 'https://github.com/adcseojun-oss/omoki/archive/refs/heads/main.zip'}}
open(os.path.join(root, 'version.json'), 'w', encoding='utf-8').write(json.dumps(out, ensure_ascii=False, indent=1))
print(len(files), 'files')
