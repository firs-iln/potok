"""Offline-only checks using ffmpeg-generated silent clips and a loopback server."""
from contextlib import contextmanager
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import unittest
import array
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
RES = Path(os.environ.get('POTOK_APP',ROOT/'Поток.app')).resolve()/'Contents/Resources'
BIN = RES/'runtime/bin'
WORKER = [str(BIN/'python3.12'),'-I','-B','-u',str(RES/'engine.py')]
CHILD = dict(PATH=str(BIN)+':/usr/bin:/bin',HOME=str(Path.home()),YTDLP_NO_PLUGINS='1',
             DENO_NO_UPDATE_CHECK='1',NO_PROXY='127.0.0.1',OPENBLAS_NUM_THREADS='1')
sys.path.insert(0, str(RES))
import components
import engine

A = dict(format_id='a', ext='webm', acodec='opus', vcodec='none', abr=135, asr=48000, audio_channels=2)
V = dict(format_id='v', ext='mp4', acodec='none', vcodec='avc1.640', width=1920, height=1080, vbr=3000, fps=30)
BOTH = dict(V, acodec='mp4a.40.2', tbr=4200, filesize=12300000)

class Cases(unittest.TestCase):
    def test_audio(self):
        p, demux, _ = engine.plan(dict(A, duration=100, formats=[A,V]), 'audio')
        self.assertEqual(p['rate'],'135 кбит/с')
        self.assertEqual(p['size'],'≈ 1,69 МБ')
        self.assertFalse(demux)
        self.assertEqual([x['id'] for x in p['formats'] if x['chosen']],['a'])
        self.assertIn('Opus',p['audio'])
    def test_video(self):
        p, _, n = engine.plan(dict(ext='mkv', duration=100, requested_formats=[V,A]), 'video')
        self.assertEqual(n,39187500)
        self.assertEqual(p['ids'],'v + a')
        self.assertEqual(p['rate'],'3,13 Мбит/с')
        self.assertEqual(p['size'],'≈ 39,19 МБ')
    def test_fragment_estimate(self):
        f=dict(A, protocol='http_dash_segments', fragments=[{}, {'duration':2}, {'duration':1}])
        p,_,n=engine.plan(f,'audio')
        self.assertEqual(n,50625)
        self.assertEqual(p['size'],'≈ 50,62 КБ')
        f['fragments'].append({})
        self.assertIsNone(engine.fragment_seconds(f))
    def test_other_bitrate(self):
        high=dict(A,format_id='other',acodec='mp4a.40.2',abr=192)
        p,_,_=engine.plan(dict(A,formats=[A,high]),'audio')
        self.assertIn('192 кбит/с',p['notes'][0])
        self.assertEqual(p['rate'],'135 кбит/с')
    def test_unknown(self):
        p, _, n = engine.plan(dict(ext='mkv', requested_formats=[dict(V, filesize=900), dict(A,abr=None)]), 'video')
        self.assertIsNone(n)
        self.assertEqual(p['size'],'Нет данных')
        self.assertEqual(p['rate'],'Нет данных')
    def test_no_fake_abr(self):
        p, demux, n = engine.plan(BOTH,'audio')
        self.assertTrue(demux)
        self.assertEqual(n,12300000)
        self.assertEqual(p['ext'],'M4A')
        self.assertEqual(p['rate'],'Нет данных')
        self.assertEqual(p['size'],'Нет данных')
        self.assertIn('12,3 МБ',p['notes'][0])
    def test_multiple_langs(self):
        p,_,_ = engine.plan(dict(A, formats=[dict(A,language='en'),dict(A,format_id='b',language='ru')]), 'audio')
        self.assertIn('Языков',p['notes'][0])
    def test_private_modes(self):
        for inp in [dict(A,is_live=True),dict(A,has_drm=True),dict(_type='playlist'),V]:
            with self.assertRaises(engine.Problem):
                engine.plan(inp,'audio')
        with self.assertRaises(engine.Problem):
            engine.plan(A,'video')
        for s in ['file:///etc/hosts','javascript:alert(1)','https://user:pass@example.org/','--config']:
            with self.assertRaises(engine.Problem):
                engine.run(dict(url=s, mode='audio'))
    def test_no_overwrite(self):
        with tempfile.TemporaryDirectory() as d:
            base=Path(d)
            f=base/'original.webm'
            f.write_bytes(b'1')
            one=engine.publish(f,base,'../Проба:тест')
            two=engine.publish(f,base,'../Проба:тест')
            self.assertEqual(one.parent,base)
            self.assertNotEqual(one,two)
            self.assertTrue(two.stem.endswith('(2)'))
    def test_must_confirm(self):
        for response in ['', '{}', '{"confirm":"true"}','{"confirm":false}']:
            with patch('engine.YoutubeDL') as y, patch('engine.save') as save, patch('engine.send'), patch('sys.stdin',io.StringIO(response)):
                y.return_value.__enter__.return_value.extract_info.return_value=A
                engine.run(dict(url='https://example.test/clip',mode='audio'))
                save.assert_not_called()
    def test_browser_opt_in_and_preview(self):
        for browser in ['', 'chrome']:
            with patch('engine.YoutubeDL') as y, patch('engine.send'), patch('sys.stdin', io.StringIO('')):
                session = y.return_value.__enter__.return_value
                session.extract_info.return_value = A
                link = 'https://example.test/owned'
                engine.run(dict(url=link,mode='audio',browser=browser))
                options = y.call_args.args[0]
                self.assertEqual(options.get('cookiesfrombrowser'), (browser,) if browser else None)
                session.extract_info.assert_called_once_with(link,download=False)
                session.process_info.assert_not_called()
    def test_weighted_progress(self):
        progress = engine.Progress()
        progress.prepare(dict(requested_formats=[dict(V,filesize=900),dict(A,filesize=100)]))
        with patch('engine.send') as send:
            progress(dict(status='downloading',info_dict=A,total_bytes=100,downloaded_bytes=50))
            self.assertAlmostEqual(send.call_args.kwargs['value'],0.95)
    def test_cancel_during_save(self):
        with tempfile.TemporaryDirectory() as dest, patch('engine.YoutubeDL') as y:
            folder=Path(dest)
            y.params={'outtmpl':{}}
            def cancel(info):
                part=Path(y.params['outtmpl']['default']).parent/'source.partial'
                part.write_bytes(b'123')
                raise engine.Cancelled()
            y.process_info.side_effect=cancel
            with self.assertRaises(engine.Cancelled):
                engine.save(y,A,folder,'audio',*engine.plan(A,'audio'))
            self.assertEqual(list(folder.iterdir()),[])
    def test_safe_error(self):
        self.assertNotIn('secret',engine.explain(Exception('https://foo?token=secret')))
        self.assertIn('вход',engine.explain(Exception('confirm you’re not a bot')))
    def test_opus_rate(self):
        with tempfile.TemporaryDirectory() as d:
            path=Path(d)/'silent.webm'
            subprocess.run(['ffmpeg','-v','error','-f','lavfi','-i','anullsrc=r=48000:cl=stereo',
                            '-t','2','-c:a','libopus',str(path)],check=True)
            actual=engine.inspect_file(path,'audio')
            self.assertIn('Звук · Opus · ≈',actual)
            self.assertIn('весь файл',actual)

    def test_split_preview(self):
        with patch('engine.uvr_available',return_value=True):
            preview=engine.plan(dict(A,duration=60),'audio')[0]
            self.assertTrue(preview['splitAvailable'])
            self.assertEqual(preview['extraSize'],'≈ 42,34 МБ')
            self.assertFalse(engine.plan(BOTH,'video')[0]['splitAvailable'])
        self.assertIn('мин',engine.plan(A,'audio')[0]['extraSize'])

    def test_split_rejected_for_video(self):
        with tempfile.TemporaryDirectory() as d, patch('engine.YoutubeDL') as y:
            with self.assertRaises(engine.Problem):
                engine.save(y,BOTH,Path(d),'video',*engine.plan(BOTH,'video'),split=True)
            y.process_info.assert_not_called()

    def test_split_error_cancel_collision(self):
        with tempfile.TemporaryDirectory() as d, patch('engine.send') as send:
            folder=Path(d)
            src=folder/'audio.m4a'
            src.write_bytes(b'original')
            for failure in (engine.Problem('UVR'), engine.Cancelled()):
                original=engine.save_group(src,folder,'Title','detail')
                self.assertEqual(send.call_args.args[0],'original')
                with patch('engine.render_stems',side_effect=failure),self.assertRaises(type(failure)):
                    engine.finish_stems(original,folder)
            for name in ['Title','Title (2)']:
                files=list((folder/name).iterdir())
                self.assertEqual([p.name for p in files],['01 Оригинал.m4a'])
                self.assertEqual(files[0].read_bytes(),b'original')

    def test_waiting_uvr_rechecks_file_and_space(self):
        with tempfile.TemporaryDirectory() as d, patch('engine.render_stems') as render:
            folder=Path(d)
            original=folder/'audio.m4a'
            original.write_bytes(b'original')
            request=dict(operation='separate',path=str(original),seconds=30,identity=engine.file_identity(original))
            with patch.object(engine.components,'CACHE',folder/'Models/model'), patch('engine.shutil.disk_usage') as disk:
                disk.return_value.free=10
                with self.assertRaisesRegex(engine.Problem,'места'):
                    engine.run(request)
                original.write_bytes(b'changed')
                with self.assertRaisesRegex(engine.Problem,'изменён'):
                    engine.run(request)
                original.unlink()
                with self.assertRaisesRegex(engine.Problem,'перемещён'):
                    engine.run(request)
                render.assert_not_called()

    def test_uvr_lock(self):
        with tempfile.TemporaryDirectory() as d, patch('engine.send') as send:
            folder=Path(d)
            source=folder/'one.m4a'
            source.write_bytes(b'audio')
            request=dict(operation='separate',path=str(source),identity=engine.file_identity(source))
            with patch.object(engine.components,'CACHE',folder/'Models/model'), (folder/'uvr.lock').open('a') as lock:
                engine.fcntl.flock(lock, engine.fcntl.LOCK_EX)
                def unlock(*args,**kwargs):
                    self.assertIn('занят',kwargs['message'])
                    engine.fcntl.flock(lock, engine.fcntl.LOCK_UN)
                send.side_effect=unlock
                with patch('engine.finish_stems') as render:
                    engine.run(request)
                    render.assert_called_once()
            self.assertFalse(list(folder.glob('.potok-*')))

class Onboarding(unittest.TestCase):
    def test_auth_error(self):
        for msg in ("Sign in to confirm you’re not a bot", "Please log in", "HTTP Error 401", "Private video"):
            self.assertEqual(engine.failure_kind(Exception(msg)), "login")
        for msg in ("failed to load cookies", "Keychain denied", "could not find firefox cookies database"):
            self.assertEqual(engine.failure_kind(Exception(msg)), "browser")
        for msg in ("HTTP Error 404", "Unsupported URL", "Network timeout", "DRM"):
            self.assertIsNone(engine.failure_kind(Exception(msg)))
        self.assertNotIn('secret',engine.explain(Exception('Sign in https://foo.test?token=secret')))

    def test_unsafe_browser_request(self):
        with patch('engine.YoutubeDL') as y:
            for url,browser in [('http://example.test/clip','chrome'),('https://foo.test/clip','unknown'),
                                ('https://user:pass@foo.test/clip','chrome')]:
                with self.assertRaises(engine.Problem):
                    engine.run(dict(url=url,mode='audio',browser=browser))
            y.assert_not_called()

    def test_install_integrity_and_reuse(self):
        import hashlib
        data = b'test model'
        with tempfile.TemporaryDirectory() as dest, patch('components.MODEL_BYTES',len(data)), \
                patch('components.MODEL_SHA',hashlib.sha256(data).hexdigest()), \
                patch('components.CACHE',Path(dest)/'cache'/'model'),patch('components.INSTALLED',Path(dest)/'no-model'), \
                patch('components.status'),patch('components.urllib.request.urlopen') as http:
            self.assertIsNone(components.locate())
            for content,url in [(data[:-1],'https://test'),(data+b'!','https://test'),
                                (b'x'*len(data),'https://test'),(data,'http://test')]:
                http.return_value = io.BytesIO(content)
                http.return_value.url = url
                with self.assertRaises(ValueError): components.install()
                self.assertEqual(list(components.CACHE.parent.iterdir()),[])
            http.return_value = io.BytesIO(data)
            http.return_value.url = 'https://test'
            self.assertEqual(components.install(),components.CACHE)
            self.assertEqual(components.locate(),components.CACHE)
            components.CACHE.write_bytes(b'broken')
            components.INSTALLED.write_bytes(data)
            self.assertEqual(components.locate(),components.INSTALLED)

    def test_missing_model_offline(self):
        with patch.dict(os.environ,CHILD,clear=True),patch('components.locate',return_value=None), \
             patch('components.install',side_effect=TimeoutError),patch('components.status') as status:
            components.check()
            self.assertEqual([x.args[0] for x in status.call_args_list],['core','fetching','unavailable'])
        with patch('components.locate',return_value=None):
            p,_,_ = engine.plan(A,'audio')
            self.assertFalse(p['splitAvailable'])

    def test_core_missing(self):
        with patch('components.shutil.which',return_value=None),patch('components.status') as status, \
             patch('components.install') as install:
            components.check()
            self.assertEqual(status.call_args.args[0],'broken')
            install.assert_not_called()

    def test_reuse_verified_model(self):
        with patch.dict(os.environ,CHILD,clear=True),patch('components.locate',return_value=components.CACHE), \
             patch('components.install') as install, patch('components.status') as status:
            components.check()
            self.assertEqual(status.call_args.args[0],'ready')
            install.assert_not_called()

class Handler(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass

@contextmanager
def local_media():
    with tempfile.TemporaryDirectory() as temp:
        base=Path(temp)
        def ff(*args):
            subprocess.run(['ffmpeg','-hide_banner','-v','error','-nostdin',*args],check=True,cwd=base,timeout=20)
        ff('-f','lavfi','-i','testsrc2=size=480x270:rate=25','-f','lavfi','-i','anullsrc=r=48000:cl=stereo',
           '-t','3','-c:v','libx264','-preset','ultrafast','-c:a','aac','-movflags','faststart','sample.mp4')
        ff('-i','sample.mp4','-vn','-c:a','copy','silent.m4a')
        ff('-i','sample.mp4','-map','0:v','-map','0:a','-c','copy','-f','dash','-seg_duration','1','streams.mpd')
        ff('-f','lavfi','-i','anoisesrc=color=pink:amplitude=0.1:r=48000:d=6.4:seed=214',
           '-ac','2','-c:a','aac','-b:a','160k','probe.m4a')
        with ThreadingHTTPServer(('127.0.0.1',0),partial(Handler,directory=str(base))) as server:
            threading.Thread(target=server.serve_forever,daemon=True).start()
            try:
                yield f'http://127.0.0.1:{server.server_port}/', base
            finally:
                server.shutdown()

class Integration(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.fixture=local_media()
        cls.url, cls.assets=cls.fixture.__enter__()
    @classmethod
    def tearDownClass(cls):
        cls.fixture.__exit__(None,None,None)
    def exercise(self,mode,name,expect,confirm=True):
        with tempfile.TemporaryDirectory(prefix='Поток % ') as out:
            request=dict(url=self.url+name, mode=mode)
            decision=dict(confirm=confirm, folder=out)
            result=subprocess.run(WORKER,
                input=json.dumps(request)+'\n'+json.dumps(decision)+'\n', text=True,
                cwd=out,capture_output=True,timeout=35,env=CHILD)
            self.assertEqual(result.returncode,0,result.stderr)
            events=[json.loads(line) for line in result.stdout.splitlines()]
            self.assertTrue(events,result.stderr)
            self.assertEqual(events[0]['event'],'preview',events)
            if not confirm:
                self.assertEqual(len(events),1)
                self.assertEqual(list(Path(out).iterdir()),[])
                return
            self.assertEqual(events[-1]['event'],'done',events)
            saved=Path(events[-1]['path'])
            self.assertEqual(list(Path(out).iterdir()),[saved])
            self.assertEqual(saved.suffix[1:].upper(),events[0]['preview']['ext'])
            probe=json.loads(subprocess.check_output(['ffprobe','-v','error','-show_streams','-show_format','-of','json',str(saved)]))
            self.assertEqual({s['codec_name'] for s in probe['streams']},expect)
            self.assertAlmostEqual(float(probe['format']['duration']),3,delta=.1)
            if name=='streams.mpd' and mode=='video':
                self.assertIn(' + ',events[0]['preview']['ids'])
                self.assertIn('≈',events[0]['preview']['size'])
                self.assertIn('0:03',events[0]['preview']['subtitle'])
            def stream_hash(path):
                return subprocess.check_output(['ffmpeg','-v','error','-i',str(path),'-map','0:a:0','-c','copy','-f','hash','-'])
            self.assertEqual(stream_hash(saved),stream_hash(self.assets/'sample.mp4'))
    def test_cancel(self): self.exercise('video','streams.mpd',None,False)
    def test_demux(self): self.exercise('audio','sample.mp4',{'aac'})
    def test_video(self): self.exercise('video','sample.mp4',{'aac','h264'})
    def test_merge(self): self.exercise('video','streams.mpd',{'aac','h264'})
    def test_audio(self): self.exercise('audio','streams.mpd',{'aac'})
    def test_m4a(self): self.exercise('audio','silent.m4a',{'aac'})

    @unittest.skipUnless(engine.uvr_available(),'UVR is not installed')
    def test_real_uvr(self):
        with tempfile.TemporaryDirectory(prefix='Поток UVR ') as out:
            inputs = [dict(url=self.url+'probe.m4a',mode='audio'),dict(confirm=True,folder=out,split=True)]
            result = subprocess.run(WORKER,
                input=''.join(json.dumps(obj)+'\n' for obj in inputs), text=True, cwd=out,
                capture_output=True,timeout=180,env=CHILD)
            self.assertEqual(result.returncode,0,result.stderr)
            events=[json.loads(line) for line in result.stdout.splitlines()]
            self.assertEqual(events[0]['event'],'preview')
            self.assertTrue(events[0]['preview']['splitAvailable'])
            ready=events[-1]
            self.assertEqual(ready['event'],'original',events)
            original=Path(ready['path'])
            self.assertEqual(list(original.parent.iterdir()),[original])
            self.assertEqual(list(Path(out).iterdir()),[original.parent])
            request=dict(operation='separate',path=str(original),identity=ready['identity'],
                         seconds=events[0]['preview']['seconds'])
            result=subprocess.run(WORKER, input=json.dumps(request)+'\n', text=True, cwd=out,
                                  capture_output=True,timeout=180,env=dict(CHILD,POTOK_UVR_THREADS='2'))
            self.assertEqual(result.returncode,0,result.stderr)
            events=[json.loads(line) for line in result.stdout.splitlines()]
            final=events[-1]
            self.assertEqual(final['event'],'done',events)
            self.assertNotIn('warning',final)
            original=Path(final['path'])
            stems=list(map(Path,final['stems']))
            self.assertEqual(list(Path(out).iterdir()),[original.parent])
            self.assertEqual(sorted(original.parent.iterdir()),[original]+stems)
            self.assertEqual([p.name for p in [original]+stems],
                ['01 Оригинал.m4a','02 Вокал.wav','03 Инструментал.wav'])
            self.assertEqual(original.read_bytes(),(self.assets/'probe.m4a').read_bytes())
            def pcm(p):
                return array.array('f',subprocess.check_output(['ffmpeg','-v','error','-i',str(p),
                    '-map','0:a:0','-ac','2','-ar','44100','-f','f32le','-']))
            mix,voice,inst=map(pcm,[original]+stems)
            self.assertEqual(len(mix),len(voice))
            self.assertEqual(len(mix),len(inst))
            self.assertGreater(max(map(abs,voice)),1e-6)
            self.assertGreater(max(map(abs,inst)),1e-6)
            self.assertLess(max(abs(m-v-i) for m,v,i in zip(mix,voice,inst)),1e-6)

if __name__=='__main__':
    if '--serve' in sys.argv:
        with local_media() as (url,_):
            print(url+'streams.mpd',flush=True)
            threading.Event().wait(600)
    else:
        unittest.main(verbosity=2)
