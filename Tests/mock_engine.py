"""Simulate two auth failures and then a successful review. No network or browser access."""
import json
import sys

req = json.loads(sys.stdin.readline())
assert req['url'].startswith('https://example.test/')
if req['browser'] == '':
    print(json.dumps(dict(event='error', kind='login')))
elif req['browser'] == 'safari':
    print(json.dumps(dict(event='error', kind='browser')))
else:
    assert req['browser'] == 'chrome'
    fields = 'subtitle ext size rate ids audio video extraSize'.split()
    preview = dict.fromkeys(fields, '')
    preview.update(title=req['mode'], splitAvailable=False, notes=[], formats=[])
    print(json.dumps(dict(event='preview',preview=preview)),flush=True)
    assert not sys.stdin.readline()
