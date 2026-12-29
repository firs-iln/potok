"""One private yt-dlp session per inspection. stdin: request, then explicit consent."""
import fcntl
import json
import math
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from urllib.parse import urlsplit

# Isolated Python (-I) does not add the application's resource directory.
sys.path.insert(0,str(Path(__file__).resolve().parent))
import components
from yt_dlp import YoutubeDL
from yt_dlp.utils import DownloadError

class Problem(Exception):
    pass

class Cancelled(BaseException):
    pass

UVR_SCRIPT = Path(__file__).with_name('separate_uvr.py')
WAV_BYTES_PER_SECOND = 44100 * 2 * 4

def uvr_available():
    return UVR_SCRIPT.is_file() and components.locate() is not None

def send(event, **fields):
    print(json.dumps(dict(event=event, **fields), ensure_ascii=False), flush=True)

def positive(value):
    try:
        n = float(value)
        return n if math.isfinite(n) and n > 0 else None
    except (TypeError, ValueError):
        return None

def number(n):
    return f'{n:.2f}'.rstrip('0').rstrip('.').replace('.', ',')

def size(n, approx=False):
    if not positive(n):
        return 'Нет данных'
    for unit in ['Б', 'КБ', 'МБ', 'ГБ', 'ТБ']:
        if n < 1000 or unit == 'ТБ':
            return ('≈ ' if approx else '') + number(n) + ' ' + unit
        n /= 1000

def duration(seconds):
    if not positive(seconds):
        return ''
    minutes, s = divmod(round(float(seconds)), 60)
    hours, m = divmod(minutes, 60)
    return f'{hours}:{m:02}:{s:02}' if hours else f'{m}:{s:02}'

def joined(*args):
    return ' · '.join(str(x) for x in args if x)

def bitrate(rate):
    if not rate:
        return ''
    return f'{number(rate / 1000)} Мбит/с' if rate >= 1000 else f'{number(rate)} кбит/с'

def video(f):
    return f.get('vcodec') != 'none'

def audio(f):
    return f.get('acodec') != 'none'

def audio_rate(f):
    return positive(f.get('abr')) or (positive(f.get('tbr')) if not video(f) else None)

def video_rate(f):
    return positive(f.get('vbr')) or (positive(f.get('tbr')) if not audio(f) else None)

def total_rate(f):
    t = positive(f.get('tbr'))
    if t:
        return t
    a, v = audio_rate(f), video_rate(f)
    if (audio(f) and not a) or (video(f) and not v):
        return None
    return (a or 0) + (v or 0) or None

def fragment_seconds(f):
    # A DASH init segment carries headers only. Don't extrapolate partial timelines.
    fragments = f.get('fragments')
    if not isinstance(fragments, list) or not fragments:
        return None
    if not fragments[0].get('duration') and f.get('protocol') == 'http_dash_segments':
        fragments = fragments[1:]
    durations = [positive(p.get('duration')) for p in fragments]
    return sum(durations) if durations and all(durations) else None

def estimate(f, seconds):
    exact = positive(f.get('filesize'))
    if exact:
        return exact, False
    approx = positive(f.get('filesize_approx'))
    if not approx and seconds and total_rate(f):
        approx = seconds * total_rate(f) * 125
    return approx, True

def pretty_codec(raw):
    if not raw or raw in ('none', 'unknown'):
        return ''
    name = raw.lower().split('.')[0]
    return {'avc1': 'H.264', 'h264':'H.264', 'hvc1':'HEVC', 'hev1':'HEVC',
            'av01':'AV1', 'vp09':'VP9', 'mp4a':'AAC', 'opus':'Opus',
            'vorbis':'Vorbis'}.get(name, name.upper())

def resolution(f):
    w, h = f.get('width'), f.get('height')
    return f'{w} × {h}' if w and h else f'{h}p' if h else ''

def audio_spec(f):
    hz = positive(f.get('asr'))
    ch = f.get('audio_channels')
    return joined(pretty_codec(f.get('acodec')) or 'Кодек неизвестен',
                  bitrate(audio_rate(f)) or 'Битрейт неизвестен',
                  number(hz / 1000) + ' кГц' if hz else '',
                  {1:'моно', 2:'стерео', 6:'5.1', 8:'7.1'}.get(ch, f'{ch} кан.' if ch else ''),
                  f.get('language'))

def video_spec(f):
    fps = positive(f.get('fps'))
    return joined(resolution(f) or 'Разрешение неизвестно',
                  number(fps) + ' fps' if fps else '', pretty_codec(f.get('vcodec')),
                  f.get('dynamic_range'), bitrate(video_rate(f)))

def audio_container(f):
    codec = (f.get('acodec') or '').split('.')[0].lower()
    return {'aac':'m4a','mp4a':'m4a','alac':'m4a','opus':'opus','mp3':'mp3',
            'vorbis':'ogg','flac':'flac','ac3':'ac3','eac3':'eac3'}.get(codec, 'mka')

def plan(info, mode):
    if info.get('_type', 'video') != 'video':
        raise Problem('Укажите ссылку на один ролик или аудиозапись. Плейлисты не поддерживаются.')
    if info.get('is_live') or info.get('live_status') in ('is_live', 'is_upcoming'):
        raise Problem('Эфир ещё не завершён. Откройте запись после окончания трансляции.')
    if info.get('has_drm') is True:
        raise Problem('Источник защищён DRM. Загрузка недоступна.')
    parts = info.get('requested_formats') or [info]
    v = next((f for f in parts if video(f)), None)
    a = next((f for f in parts if audio(f)), None)
    if mode == 'video' and not v:
        raise Problem('У этой ссылки нет видео. Выберите «Только аудио».')
    if not a:
        raise Problem('Источник не предлагает доступной звуковой дорожки.')
    demux = mode == 'audio' and v is not None
    ext = audio_container(a) if demux else info.get('ext', '')
    if not re.fullmatch('[a-zA-Z0-9]{1,12}', ext):
        raise Problem('Источник не сообщил безопасный формат файла.')
    secs = positive(info.get('duration')) or max((fragment_seconds(f) or 0 for f in parts), default=0) or None
    sizes = [estimate(f, secs) for f in parts]
    transfer = sum(n for n, _ in sizes) if all(n for n, _ in sizes) else None
    approximate = any(approx for _, approx in sizes)
    output = transfer
    notes = []
    if demux:
        output = secs * audio_rate(a) * 125 if secs and audio_rate(a) else None
        notes.append('Отдельной дорожки нет. Скачаем видео (' + (size(transfer, approximate) if transfer else 'размер неизвестен')
                     + ') и оставим только звук без перекодирования.')
    elif len(parts) > 1:
        notes.append('Видео и звук идут отдельно. FFmpeg объединит их без перекодирования.')
    if not audio_rate(a):
        notes.append('Источник не указал битрейт звука. Общий битрейт файла не подставляется вместо него.')
    formats = [f for f in (info.get('formats') or parts) if (audio(f) or video(f))
               and f.get('has_drm') is not True and f.get('ext') != 'mhtml']
    langs = {f.get('language') for f in formats if audio(f) and f.get('language')}
    if len(langs) > 1:
        notes.append(f'Языков аудио: {len(langs)}. Выбранная дорожка — {a.get("language") or "язык не указан"}.')
    if mode == 'audio' and not demux and audio_rate(a):
        highest = max((audio_rate(f) or 0 for f in formats if audio(f) and not video(f)), default=0)
        if highest > audio_rate(a) + 1:
            notes.append(f'Есть дорожка с битрейтом {bitrate(highest)}. При выборе yt-dlp также учитывает кодек, язык и качество источника.')
    if mode == 'video' and v.get('dynamic_range') not in ('SDR', None, 'unknown'):
        notes.append('Видео с расширенным динамическим диапазоном. Цвета зависят от экрана и плеера.')
    ids = [str(f.get('format_id', '?')) for f in parts]
    rows = []
    for f in reversed(formats):
        fid = str(f.get('format_id', '?'))
        kind = 'Видео + звук' if video(f) and audio(f) else 'Видео' if video(f) else 'Аудио'
        rows.append(dict(id=fid, chosen=fid in ids, kind=kind, ext=(f.get('ext') or '?').upper(),
                         details=joined(video_spec(f) if video(f) else '',
                                        audio_spec(f) if audio(f) else ''),
                         size=size(*estimate(f, secs)), rate=bitrate(total_rate(f)) or '—'))
    rate = audio_rate(a) if mode == 'audio' else (
        sum(total_rate(f) for f in parts) if all(total_rate(f) for f in parts) else None)
    preview = dict(title=info.get('title') or 'Без названия',
                   subtitle=joined(info.get('uploader') or info.get('channel') or
                                   (urlsplit(info.get('webpage_url') or '').hostname if info.get('extractor_key') == 'Generic' else info.get('extractor_key')),
                                   duration(secs)), ext=ext.upper(),
                   size=size(output, approximate or demux or len(parts) > 1),
                   rate=bitrate(rate) or 'Нет данных', ids=' + '.join(ids),
                   audio=audio_spec(a), video=video_spec(v) if mode == 'video' else '',
                   notes=notes, formats=rows,
                   splitAvailable=mode == 'audio' and uvr_available(),
                   extraSize=size(2 * WAV_BYTES_PER_SECOND * secs, True) if secs else '≈ 42,34 МБ/мин',
                   sourceID=str(info.get('id') or ''), seconds=secs)
    return preview, demux, transfer

def safe_name(title):
    stem = re.sub(r'[\x00-\x1f\x7f/:\\\u202a-\u202e\u2066-\u2069]', '_', title)
    return stem.encode()[:180].decode(errors='ignore').strip(' .') or 'Медиа'

def publish(src, folder, title):
    # Exclusive publication, including when two windows finish simultaneously.
    for n in range(1, 10001):
        dest = folder / (safe_name(title) + (f' ({n})' if n > 1 else '') + src.suffix)
        try:
            os.link(src, dest)
            return dest
        except FileExistsError:
            continue
        except OSError:
            # FAT/exFAT volumes lack hard links.
            try:
                out = dest.open('xb')
            except FileExistsError:
                continue
            try:
                with out, src.open('rb') as inp:
                    shutil.copyfileobj(inp, out, length=1024**2)
            except BaseException:
                dest.unlink(missing_ok=True)
                raise
            return dest
    raise Problem('Не удалось подобрать свободное имя файла.')

def inspect_file(path, mode):
    probe = subprocess.run(['ffprobe','-v','error','-show_entries',
        'format=duration,bit_rate:stream=codec_type,codec_name,bit_rate,width,height:stream_disposition=attached_pic',
        '-of','json',str(path)], capture_output=True, timeout=45)
    if probe.returncode:
        raise Problem('FFprobe не смог прочитать результат. Попробуйте проверить ссылку заново.')
    meta = json.loads(probe.stdout)
    streams = meta.get('streams', [])
    a = next((s for s in streams if s['codec_type']=='audio'), None)
    v = next((s for s in streams if s['codec_type']=='video' and not s.get('disposition',{}).get('attached_pic')), None)
    if not a or (mode == 'video') != bool(v):
        raise Problem('Состав дорожек не совпал с выбранным. Файл не сохранён.')
    fmt = meta.get('format', {})
    rate = positive(fmt.get('bit_rate'))
    abr = positive(a.get('bit_rate'))
    seconds = positive(fmt.get('duration'))
    # Opus/WebM commonly lacks a stream bitrate. Sum packet sizes without decoding.
    if not abr and not v and seconds:
        with subprocess.Popen(['ffprobe', '-v', 'error', '-select_streams', 'a:0',
                               '-show_entries', 'packet=size', '-of', 'csv=p=0', str(path)],
                              stdout=subprocess.PIPE, stderr=subprocess.DEVNULL) as reader:
            length = sum(int(s) for line in reader.stdout
                         if (s := line.split(b',',1)[0].strip()).isdigit())
            if reader.wait() == 0 and length:
                abr = length * 8 / seconds
    properties = joined(path.suffix[1:].upper(), size(path.stat().st_size), duration(seconds),
                        resolution(v) if v else '', ('весь файл ≈ ' + bitrate(rate/1000)) if rate else '')
    sound = joined('Звук', pretty_codec(a.get('codec_name')),
                   ('≈ ' + bitrate(abr/1000)) if abr else 'Битрейт неизвестен')
    return properties + '\n' + sound

class Logger:
    def __init__(self):
        self.incomplete = False
    def debug(self, msg):
        pass
    def warning(self, msg):
        if any(s in msg.lower() for s in ('some formats', 'formats may be missing', 'challenge solving failed', 'missing a url')):
            self.incomplete = True
    def error(self, msg):
        pass

class Progress:
    def __init__(self):
        self.last = 0
        self.ids = []
        self.weights = []
    def prepare(self, info):
        parts = info.get('requested_formats') or [info]
        self.ids = [str(f.get('format_id','')) for f in parts]
        sizes = [estimate(f,positive(info.get('duration')) or fragment_seconds(f))[0] for f in parts]
        self.weights = sizes if all(sizes) else [1 for _ in parts]
    def __call__(self, data):
        now = time.monotonic()
        if data['status'] != 'downloading' or now - self.last < .22:
            return
        self.last = now
        fid = str(data['info_dict'].get('format_id', ''))
        total = data.get('total_bytes') or data.get('total_bytes_estimate')
        done = data.get('downloaded_bytes') or 0
        idx = self.ids.index(fid) if fid in self.ids else 0
        value = None
        if total and self.weights:
            value = (sum(self.weights[:idx]) + self.weights[idx] * min(1, done/total)) / sum(self.weights)
        speed = data.get('speed')
        send('progress', value=value, message=joined(
            f'Поток {idx + 1} из {len(self.ids)}' if len(self.ids)>1 else 'Загрузка',
            size(done) if done else '', (size(speed) + '/с') if speed else '',
            ('осталось ' + duration(data['eta'])) if data.get('eta') else ''))

def make_track_folder(folder, title):
    for n in range(1, 10001):
        group = folder / (safe_name(title) + (f' ({n})' if n > 1 else ''))
        try:
            group.mkdir()
            return group
        except FileExistsError:
            continue
    raise Problem('Не удалось подобрать имя папки для трёх дорожек.')

def render_stems(src, stage):
    if not uvr_available():
        raise Problem('Не найдена модель Inst HQ 3 или среда UVR. Проверьте установку.')
    cmd = [sys.executable, '-I', '-B', '-u', str(UVR_SCRIPT), str(src), str(stage)]
    frames = 0
    with subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, text=True) as worker:
        try:
            for line in worker.stdout:
                status = json.loads(line)
                if 'message' in status:
                    send('progress', message=status['message'], value=status.get('value'))
                elif 'frames' in status:
                    frames = status['frames']
            if worker.wait() or not frames:
                raise Problem('Не удалось завершить разделение UVR. Проверьте модель в меню «Компоненты» и свободное место.')
        finally:
            if worker.poll() is None:
                worker.terminate()
    send('progress', message='Проверяем длину и формат обеих дорожек')
    paths = [stage / 'vocals.wav', stage / 'instrumental.wav']
    for path in paths:
        probe = subprocess.run(['ffprobe', '-v', 'error', '-of', 'json',
                                '-show_entries', 'stream=codec_name,channels,sample_rate,duration_ts',
                                str(path)], capture_output=True, timeout=30)
        if probe.returncode:
            raise Problem('Не удалось прочитать дорожки UVR.')
        streams = json.loads(probe.stdout)['streams']
        if (len(streams) != 1 or streams[0].get('codec_name') != 'pcm_f32le'
                or streams[0].get('channels') != 2 or streams[0].get('sample_rate') != '44100'
                or streams[0].get('duration_ts') != frames):
            raise Problem('Не совпали длина или формат дорожек UVR.')
    return paths

def file_identity(path):
    stat = path.stat()
    return f'{stat.st_dev}:{stat.st_ino}:{stat.st_size}:{stat.st_mtime_ns}'

def save_group(path, folder, title, detail):
    group = make_track_folder(folder, title)
    try:
        original = publish(path, group, '01 Оригинал')
    except BaseException:
        if not any(group.iterdir()):
            group.rmdir()
        raise
    # The completed download survives model failures and user cancellation.
    send('original', path=str(original), message=detail, identity=file_identity(original))
    return original

def separate(request):
    # A second launch of Potok must also wait before importing the model.
    support = components.CACHE.parent.parent
    support.mkdir(parents=True, exist_ok=True)
    with (support / 'uvr.lock').open('a') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            send('progress', message='UVR занят в другом окне · ждём освобождения')
            fcntl.flock(lock, fcntl.LOCK_EX)
        original = Path(request['path'])
        if (not original.is_absolute() or original.is_symlink() or not original.is_file()
                or request.get('identity') != file_identity(original)):
            raise Problem('Оригинал перемещён или изменён. Разделение отменено.')
        group = original.parent
        needed = 3 * WAV_BYTES_PER_SECOND * (positive(request.get('seconds')) or 0) + 65536
        if needed > shutil.disk_usage(group).free:
            raise Problem('Недостаточно места для двух дорожек WAV и временного файла UVR.')
        with tempfile.TemporaryDirectory(prefix='.potok-', dir=group) as temp:
            finish_stems(original, Path(temp))

def finish_stems(original, stage):
    group = original.parent
    stems = []
    try:
        rendered = render_stems(original, stage)
        for src, name in zip(rendered, ('02 Вокал', '03 Инструментал')):
            stems.append(publish(src, group, name))
    except BaseException:
        for stem in stems:
            stem.unlink(missing_ok=True)
        raise
    send('done', path=str(original), stems=[str(p) for p in stems])

def save(ydl, info, folder, mode, preview, demux, transfer, split=False):
    if not folder.is_dir():
        raise Problem('Папка недоступна. Выберите другую папку.')
    if split and (mode != 'audio' or not uvr_available()):
        raise Problem('Разделение UVR недоступно. Проверьте модель Inst HQ 3 и выберите режим аудио.')
    needed = (transfer or 0) * (2 if demux or info.get('requested_formats') else 1)
    if split:
        # Two floating-point WAVs plus one decoded stereo buffer on disk.
        needed += 3 * WAV_BYTES_PER_SECOND * (preview.get('seconds') or 0) + 65536
    if needed > shutil.disk_usage(folder).free:
        raise Problem('Недостаточно места для загрузки и временных файлов.')
    with tempfile.TemporaryDirectory(prefix='.potok-', dir=folder) as temp:
        stage = Path(temp)
        ydl.params['outtmpl']['default'] = str(stage).replace('%','%%') + '/source.%(ext)s'
        # Use the exact resolved formats that were shown. No second choice or fallback.
        ydl.process_info(dict(info))
        path = stage / ('source.' + info['ext'])
        if not path.is_file() or path.is_symlink():
            raise Problem('Не удалось получить выбранные потоки. Проверьте ссылку повторно.')
        if demux:
            send('progress', message='Извлекаем аудиодорожку')
            dest = stage / ('audio.' + preview['ext'].lower())
            res = subprocess.run(['ffmpeg','-nostdin','-v','error','-i',str(path),
                         '-map','0:a:0','-c:a','copy','-vn',str(dest)], capture_output=True)
            if res.returncode:
                raise Problem('Не удалось сохранить дорожку в исходном кодеке. Перекодирование отключено.')
            path = dest
        send('progress', message='Проверяем файл')
        detail = inspect_file(path, mode)
        if split:
            save_group(path, folder, preview['title'], detail)
            return
        result = publish(path, folder, preview['title'])
    send('done', path=str(result), message=detail)

def run(request):
    if request.get('operation') == 'separate':
        return separate(request)
    link = request['url'].strip()
    url = urlsplit(link)
    if url.scheme not in ('https','http') or not url.hostname or url.username is not None:
        raise Problem('Вставьте прямую ссылку HTTP или HTTPS без логина и пароля.')
    mode, browser = request['mode'], request.get('browser', '')
    if mode not in ('video','audio') or browser not in ('','chrome','firefox','safari','brave','edge','chromium','opera','vivaldi','whale'):
        raise Problem('Неизвестный режим или браузер.')
    if not all(shutil.which(x) for x in ('ffmpeg','ffprobe')):
        raise Problem('Компоненты FFmpeg отсутствуют. Заново скопируйте «Поток» из полного архива.')
    progress, logger = Progress(), Logger()
    opts = dict(format='bv*+ba/b' if mode=='video' else 'ba/b',
                logger=logger, quiet=True, noprogress=True, noplaylist=True,
                extract_flat='in_playlist', playlist_items='1', check_formats=False,
                socket_timeout=25, retries=3, fragment_retries=3, skip_unavailable_fragments=False,
                progress_hooks=[progress], postprocessor_hooks=[postprocess],
                overwrites=False, cachedir=False, color='never')
    if browser:
        if url.scheme != 'https' or '\\' in link or any(c.isspace() for c in link):
            raise Problem('Для входа в браузере нужна ссылка HTTPS.')
        opts['cookiesfrombrowser'] = (browser,)
    with YoutubeDL(opts) as ydl:
        info = ydl.extract_info(link, download=False)
        if not info:
            raise Problem('Не удалось прочитать данные по ссылке.')
        preview, demux, transfer = plan(info, mode)
        if logger.incomplete:
            preview['notes'].insert(0, 'Сервис вернул неполный список. Выбран лучший из доступных здесь вариантов.')
        progress.prepare(info)
        send('preview', preview=preview)
        answer = sys.stdin.readline()
        if not answer:
            return
        decision = json.loads(answer)
        if decision.get('confirm') is not True:
            return
        folder = Path(decision['folder'])
        if not folder.is_absolute():
            raise Problem('Укажите папку сохранения.')
        save(ydl, info, folder, mode, preview, demux, transfer, split=decision.get('split') is True)

def postprocess(data):
    if data['status'] == 'started':
        send('progress', message='Собираем файл без перекодирования')

def failure_kind(exc):
    if isinstance(exc, Problem):
        return None
    text = str(exc).casefold()
    # yt-dlp can wrap a failed cookie import in DownloadError (e.g. TCC denial).
    cause = exc
    for _ in range(6):
        if type(cause).__name__ == 'CookieLoadError':
            return 'browser'
        if cause is None:
            break
        cause = cause.__cause__ or cause.__context__
    if any(t in text for t in ('cookie database','cookies database','failed to decrypt',
             'could not copy chrome cookie','keychain','failed to load cookies',
             'error loading cookies','cookies.binarycookies')):
        return 'browser'
    if any(t in text for t in ('sign in','sign-in','not a bot','login required','log in','confirm your age',
                               'authentication required','requires authentication','http error 401',
                               'only available to registered','members-only','private video','requires a login',
                               'подтвердите, что вы не робот','войдите в аккаунт')):
        return 'login'
    return None

def explain(exc):
    if isinstance(exc, Problem):
        return str(exc)
    if failure_kind(exc) == 'browser':
        return 'Не удалось прочитать сеанс браузера. Проверьте профиль и разрешения macOS.'
    if failure_kind(exc) == 'login':
        return 'Сервис запрашивает вход или подтверждение доступа к записи.'
    txt = str(exc).lower()
    for terms, message in [
        (('cookies','keychain','cookie database'), 'Не удалось прочитать сеанс браузера. Проверьте выбранный браузер и разрешения macOS.'),
        (('unsupported url','not a valid url'), 'Ссылка не поддерживается. Проверьте адрес страницы с записью.'),
        (('requested format','no video formats','no formats'), 'Не найден подходящий формат со звуком. Проверьте доступ к записи.'),
        (('drm',), 'Запись защищена DRM. Загрузка недоступна.'),
        (('403','forbidden'), 'Доступ закрыт или ссылка устарела. Проверьте доступ к записи и повторите анализ.'),
        (('404','unavailable','private video'), 'Запись недоступна. Проверьте ссылку и доступ к ней.'),
        (('no space left',), 'Недостаточно свободного места для сохранения.'),
        (('permission denied','operation not permitted'), 'Нет доступа. Проверьте папку сохранения и разрешения macOS.'),
        (('timed out','resolve','nodename','network','connection','urlopen'), 'Не удалось связаться с сервисом. Проверьте подключение и повторите попытку.'),
    ]:
        if any(term in txt for term in terms):
            return message
    # yt-dlp exceptions can contain signed URLs or browser data. Never forward raw logs.
    if isinstance(exc, DownloadError):
        return 'Сервис не отдал запись. Проверьте ссылку, доступ и версию yt-dlp.'
    return f'Не удалось обработать запись ({type(exc).__name__}). Попробуйте другую ссылку или папку.'

def stop(*_):
    raise Cancelled()

if __name__ == '__main__':
    try:
        if os.getpgrp() != os.getpid():
            os.setpgid(0, 0)
        signal.signal(signal.SIGTERM, stop)
        run(json.loads(sys.stdin.readline()))
    except (Cancelled, BrokenPipeError, KeyboardInterrupt):
        pass
    except Exception as exc:
        send('error', message=explain(exc), kind=failure_kind(exc))
