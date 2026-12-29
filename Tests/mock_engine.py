"""Simulate worker messages and hold each job until its own test signal."""
import json
from pathlib import Path
import sys
import time

root = Path(__file__).parent

def emit(event, **fields):
    print(json.dumps(dict(event=event, **fields)), flush=True)

def hold(name):
    for _ in range(1200):
        if (root / name).exists():
            return
        time.sleep(0.02)
    raise TimeoutError(name)

def preview(title, ids='a'):
    fields = 'subtitle ext size rate audio video extraSize'.split()
    emit('preview', preview=dict(**dict.fromkeys(fields, ''), title=title, ids=ids,
                                splitAvailable=True, notes=[], formats=[]))

def run(req):
    if req.get('operation') == 'separate':
        src = Path(req['path'])
        assert src.is_file() and req['identity'] == 'id' and 'browser' not in req
        emit('progress', message='UVR', value=0.25)
        hold(src.name + '-uvr')
        emit('done', path=str(src), stems=['/vocals.wav', '/instrument.wav'])
        return
    assert req['url'].startswith('https://example.test/')
    name = req['url'].split('/')[-1]
    if name.startswith('job'):
        assert req['browser'] == ('chrome' if name == 'job3' else '')
        preview(name, 'changed' if (root / (name + '-changed')).exists() else 'a')
        line = sys.stdin.readline()
        if not line:
            return
        answer = json.loads(line)
        assert answer['confirm'] and answer['folder'] == str(root)
        assert answer['split'] == (req['mode'] == 'audio')
        emit('progress', message='Downloading', value=0.5)
        hold(name)
        if name == 'jobError':
            emit('error', message='Simulated failure')
        else:
            emit('original' if answer['split'] else 'done', path=str(root / name), identity='id', message='Result')
    elif req['browser'] == '':
        emit('error', kind='login')
    elif req['browser'] == 'safari':
        emit('error', kind='browser')
    else:
        assert req['browser'] == 'chrome'
        preview(req['mode'])
        assert not sys.stdin.readline()

run(json.loads(sys.stdin.readline()))
