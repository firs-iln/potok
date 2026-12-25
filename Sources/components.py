"""Portable runtime checks and atomic installation of the public Inst HQ 3 weights."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import signal
import ssl
import subprocess
import tempfile
import urllib.request

MODEL_NAME = 'UVR-MDX-NET-Inst_HQ_3.onnx'
MODEL_BYTES = 66_759_214
MODEL_SHA = '317554b07fe1ea5279a77f2b1520a41ea4b93432560c4ffd08792c30fddf9adc'
MODEL_URL = 'https://github.com/TRvlvr/model_repo/releases/download/all_public_uvr_models/' + MODEL_NAME
INSTALLED = Path('/Applications/Ultimate Vocal Remover.app/Contents/Resources/models/MDX_Net_Models') / MODEL_NAME
CACHE = Path.home() / 'Library/Application Support/Поток/Models' / MODEL_NAME
TOOLS = Path(__file__).resolve().parent / 'runtime/bin'


def valid(path):
    try:
        if path.is_symlink() or not path.is_file() or path.stat().st_size != MODEL_BYTES:
            return False
        with path.open('rb') as file:
            return hashlib.file_digest(file,'sha256').hexdigest() == MODEL_SHA
    except OSError:
        return False


def locate():
    return next((p for p in (CACHE, INSTALLED) if valid(p)), None)


def status(event, **fields):
    print(json.dumps(dict(event=event, **fields),ensure_ascii=False),flush=True)


def install():
    import certifi
    CACHE.parent.mkdir(parents=True,exist_ok=True,mode=0o700)
    if shutil.disk_usage(CACHE.parent).free < MODEL_BYTES + 2**20:
        raise OSError('disk')
    req = urllib.request.Request(MODEL_URL,headers={'User-Agent':'Potok-macOS/1.4'})
    context = ssl.create_default_context(cafile=certifi.where())
    with tempfile.TemporaryDirectory(dir=CACHE.parent,prefix='.install-') as name:
        temp = Path(name)/MODEL_NAME
        with urllib.request.urlopen(req,timeout=45,context=context) as response, temp.open('xb') as out:
            if not response.url.startswith('https://'):
                raise ValueError('insecure')
            while block := response.read(512*1024):
                if out.tell()+len(block)>MODEL_BYTES:
                    raise ValueError('size')
                out.write(block)
                status('fetching',value=out.tell()/MODEL_BYTES)
        if not valid(temp):
            raise ValueError('corrupt')
        os.replace(temp,CACHE)
    return CACHE


def check():
    try:
        import yt_dlp, certifi, sqlite3
        from yt_dlp_ejs.yt import solver
        from Cryptodome.Cipher import AES
        if not (solver.core() and solver.lib()):
            raise RuntimeError('missing JS bundle')
        versions = [yt_dlp.version.__version__]
        for tool in ('ffmpeg','ffprobe','deno'):
            path = shutil.which(tool)
            if not path or Path(path).parent.resolve() != TOOLS:
                raise RuntimeError('missing bundled tool')
            out = subprocess.check_output([path,'--version' if tool=='deno' else '-version'],
                                          timeout=18,stderr=subprocess.DEVNULL,text=True)
            if tool != 'ffprobe':
                versions.append(out.splitlines()[0].split()[1 if tool=='deno' else 2])
        status('core',versions=versions)
    except Exception:
        status('broken',message='Не удалось запустить компоненты. Заново скопируйте «Поток» из полного архива.')
        return
    try:
        import numpy, onnxruntime
    except Exception:
        status('unavailable',message='Не запускается модуль разделения. Переустановите «Поток» из полного архива.')
        return
    model = locate()
    if not model:
        status('fetching',value=0)
        try:
            model = install()
        except ValueError:
            status('unavailable',message='Файл модели не прошёл проверку. Повторите загрузку или обновите «Поток».')
            return
        except Exception:
            status('unavailable',message='Не удалось загрузить Inst HQ 3. Проверьте подключение к GitHub и свободное место.')
            return
    status('ready',message='Inst HQ 3 · ' + ('из Ultimate Vocal Remover' if model==INSTALLED else 'установлена локально'))


def stop(*_):
    # Unwind TemporaryDirectory when the window closes during the model download.
    raise SystemExit(0)


if __name__ == '__main__':
    signal.signal(signal.SIGTERM,stop)
    check()
