"""Prints why a process died and the stack of the thread that did, from an Apple .ips crash report."""
import json
import sys

head, body = open(sys.argv[1], encoding='utf-8').read().split('\n', 1)
d = json.loads(body)
print('CRASH', json.loads(head).get('timestamp'), d.get('exception'), d.get('asi'))
for reason in (d.get('termination') or {}).get('reasons', []):
    print('  ', reason[-700:])
images = d['usedImages']
for t in d['threads']:
    if t.get('triggered'):
        for f in t['frames'][:40]:
            image = images[f['imageIndex']].get('name', '?')
            print('  ', image, f.get('symbol', hex(f['imageOffset'])), f.get('sourceFile', ''), f.get('sourceLine', ''))
