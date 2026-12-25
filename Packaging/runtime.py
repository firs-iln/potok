"""Prepare the relocatable Apple Silicon runtime in a private build directory."""
from pathlib import Path
import hashlib
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / '.build' / 'vendor'
CACHE.mkdir(exist_ok=True, parents=True)
HERE = ROOT / 'Packaging'
PYTHON = ('https://github.com/astral-sh/python-build-standalone/releases/download/20261215/'
          'cpython-3.12.16%2B20261215-aarch64-apple-darwin-install_only_stripped.tar.gz')
FF = 'ffmpeg-9.1'
PY_SHA = '608715a9847420a9928bdf8d2fb8138b85fdd688880a5f957c25513160597255'
FF_SHA = '1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433'

def digest(file):
    return hashlib.sha256(file.read_bytes()).hexdigest()

def fetch(url, name, expected):
    target = CACHE / name
    if not target.is_file() or digest(target) != expected:
        data = target.with_suffix('.partial')
        subprocess.run(['/usr/bin/curl','-fLsS','--proto','=https','--proto-redir','=https',
                        '--retry','3','--max-time','360',url,'-o',str(data)],check=True)
        if digest(data) != expected:
            raise RuntimeError('Unexpected SHA-256 for ' + name)
        data.replace(target)
    return target

def python_runtime(dst, work):
    archive = fetch(PYTHON, 'python.tar.gz', PY_SHA)
    subprocess.run(['/usr/bin/tar','-xf',str(archive),'-C',str(work)],check=True)
    src = work / 'python'
    py = src / 'bin/python3.12'
    wheels = CACHE / 'wheels'
    wheels.mkdir(exist_ok=True)
    lock = HERE / 'requirements.lock'
    pip = [str(py),'-I','-B','-m','pip','--isolated','--disable-pip-version-check','--no-cache-dir']
    flags = ['--require-hashes','--no-deps','--only-binary=:all:','-r',str(lock)]
    needed = {line.strip().split('sha256:')[-1] for line in lock.read_text().splitlines() if line}
    if not needed.issubset({digest(w) for w in wheels.glob('*.whl')}):
        subprocess.run(pip+['download','--dest',str(wheels)]+flags,check=True)
    bindir = dst / 'bin'
    bindir.mkdir(parents=True)
    shutil.copy2(py,bindir / py.name)
    stdlib = dst / 'lib/python3.12'
    shutil.copytree(src/'lib/python3.12',stdlib,
                    ignore=shutil.ignore_patterns('site-packages','ensurepip','idlelib','tkinter',
                                                 '_tkinter*','__pycache__','*.pyc','turtledemo'))
    packages = stdlib/'site-packages'
    subprocess.run(pip+['install','-q','--no-index','--find-links',str(wheels),'--no-compile',
                        '--target',str(packages)]+flags,check=True)
    shutil.copy2(packages/'bin/deno',bindir/'deno')
    # Drop pip entry points with build-machine shebangs. The app uses the Python API.
    shutil.rmtree(packages/'bin')
    for item in packages.rglob('direct_url.json'):
        item.unlink()
    for item in packages.glob('*/tests'):
        if item.is_dir():
            shutil.rmtree(item)
    # The sample networks are unrelated to the app's signed-off model.
    for sample in (packages/'onnxruntime/datasets').glob('*.onnx'):
        sample.unlink()
    return bindir

def ffmpeg_runtime(bindir):
    fetch('https://ffmpeg.org/releases/'+FF+'.tar.xz', FF+'.tar.xz', FF_SHA)
    stage = CACHE / FF / 'stage/usr/local'
    recipe = HERE/'build-ffmpeg.sh'
    stamp = CACHE / 'ffmpeg.stamp'
    if not (stage/'bin/ffprobe').exists() or not stamp.exists() or stamp.read_text()!=digest(recipe):
        subprocess.run(['/bin/bash',str(recipe)],check=True)
        stamp.write_text(digest(recipe))
    for src in [stage/'bin/ffmpeg',stage/'bin/ffprobe',*sorted((stage/'lib').glob('*.dylib'))]:
        if src.suffix != '.dylib' or len(src.name.split('.')) == 3:
            shutil.copy2(src,bindir/src.name)
    shutil.copy2(CACHE/FF/'COPYING.LGPLv2.1',bindir.parent/'FFmpeg-LICENSE.txt')

def prepare():
    output = CACHE / 'runtime'
    key = hashlib.sha256(b''.join(p.read_bytes() for p in (Path(__file__),HERE/'requirements.lock',
                                                          HERE/'build-ffmpeg.sh'))).hexdigest()
    if ((output/'stamp').exists() and (output/'stamp').read_text()==key and
            (CACHE/(FF+'.tar.xz')).is_file() and digest(CACHE/(FF+'.tar.xz'))==FF_SHA):
        return
    with tempfile.TemporaryDirectory(dir=CACHE) as name:
        work = Path(name)
        dst = work/'runtime'
        binpath = python_runtime(dst,work)
        ffmpeg_runtime(binpath)
        env = dict(PATH=str(binpath)+':/usr/bin:/bin',HOME=name, DENO_NO_UPDATE_CHECK='1')
        for tool in ['ffmpeg','ffprobe','deno']:
            subprocess.run([str(binpath/tool),'--version' if tool=='deno' else '-version'],
                           stdout=subprocess.DEVNULL,check=True,env=env)
        subprocess.run([str(binpath/'python3.12'),'-I','-B','-c',
                        'import yt_dlp,yt_dlp_ejs,onnxruntime,numpy,Cryptodome,certifi,sqlite3,ssl'],
                       check=True,env=env)
        (dst/'stamp').write_text(key)
        if output.exists():
            output.rename(work/'old')
        dst.rename(output)

if __name__ == '__main__':
    prepare()
