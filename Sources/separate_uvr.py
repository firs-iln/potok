"""Offline stereo MDX inference with the verified Inst HQ 3 weights."""
import json
import os
from pathlib import Path
import subprocess
import sys
import time
from contextlib import contextmanager

sys.path.insert(0,str(Path(__file__).resolve().parent))
import components
import numpy as np
import onnxruntime as ort

RATE = 44100
HOP = 1024
MIX_BYTES = RATE * 2 * 4
def notify(label, fraction=None):
    print(json.dumps({'message': label, 'value': fraction}, ensure_ascii=False), flush=True)


class Instrumental:
    """One MDX model instance. The input planes are Re L, Im L, Re R, Im R."""
    def __init__(self):
        model = components.locate()
        if not model:
            raise ValueError('Missing or unverified model')
        # Parameters published with Inst HQ 3, valid only for the pinned model.
        self.scale = 1.022
        self.bins = 3072
        self.frames = 256
        self.fft = 6144
        self.trim = self.fft // 2
        self.length = (self.frames - 1) * HOP
        self.valid = self.length - self.fft
        self.stride = HOP * (self.frames * 3 // 4)
        self.window = np.hanning(self.fft + 1)[:-1].astype(np.float32)
        self.norm = np.zeros(self.length + self.fft, dtype=np.float32)
        for t in range(0, self.length + 1, HOP):
            self.norm[t:t + self.fft] += self.window ** 2

        options = ort.SessionOptions()
        limit = min(4, max(1, (os.cpu_count() or 2) // 2))
        options.intra_op_num_threads = max(1, min(limit, int(os.environ.get('POTOK_UVR_THREADS', limit))))
        options.add_session_config_entry('session.intra_op.allow_spinning', '0')
        options.inter_op_num_threads = 1
        self.session = ort.InferenceSession(str(model), sess_options=options, providers=['CPUExecutionProvider'])
        inp = self.session.get_inputs()[0]
        if list(inp.shape[1:]) != [4, self.bins, self.frames] or self.valid <= self.stride:
            raise ValueError('Incompatible UVR model')
        self.input, self.output = inp.name, self.session.get_outputs()[0].name
        self.run_options = ort.RunOptions()

    def encode(self, wave):
        centered = np.pad(wave.T, ((0, 0), (self.trim, self.trim)), mode='reflect')
        frames = np.lib.stride_tricks.sliding_window_view(centered, self.fft, axis=1)[:, ::HOP]
        spectrum = np.fft.rfft(frames * self.window, axis=2)[:, :, :self.bins]
        planes = np.empty((1, 4, self.bins, self.frames), dtype=np.float32)
        planes[0, ::2] = spectrum.real.transpose(0, 2, 1)
        planes[0, 1::2] = spectrum.imag.transpose(0, 2, 1)
        planes[:, :, :3] = 0
        return planes

    def decode(self, planes):
        spectrum = np.zeros((2, self.frames, self.trim + 1), dtype=np.complex64)
        spectrum[:, :, :self.bins] = (planes[0, ::2] + 1j * planes[0, 1::2]).transpose(0, 2, 1)
        frames = np.fft.irfft(spectrum, n=self.fft, axis=2).astype(np.float32)
        audio = np.zeros((2, self.norm.size), dtype=np.float32)
        for i in range(self.frames):
            t = i * HOP
            audio[:, t:t+self.fft] += frames[:, i] * self.window
        # Discard STFT padding and the unreliable half-window at each model boundary.
        middle = slice(self.fft, -self.fft)
        return (audio[:, middle] / self.norm[middle]).T

    def predict(self, wave, halfway):
        if not np.any(wave):
            return np.zeros((self.valid, 2), dtype=np.float32)
        x = self.encode(wave)
        def run(y):
            return self.session.run([self.output], {self.input: y}, self.run_options)[0]
        # Opposite polarity passes cancel the network's input-independent noise.
        pred = run(x)
        halfway()
        pred -= run(-x)
        pred *= self.scale / 2
        return self.decode(pred)


def separate(mix, model, progress):
    """Emit disjoint chunks after crossfading adjacent overlapping predictions."""
    stride, width, trim = model.stride, model.valid, model.trim
    overlap = width - stride
    ramp = ((1 - np.cos(np.linspace(0, np.pi, overlap))) / 2).astype(np.float32)[:, None]
    count = 1 + max(0, (len(mix) - width + stride - 1) // stride)
    previous = None
    for i in range(count):
        start = i * stride
        wave = np.zeros((model.length, 2), dtype=np.float32)
        left = max(0, start - trim)
        right = min(len(mix), start + width + trim)
        offset = left - start + trim
        wave[offset:offset + right - left] = mix[left:right]
        result = model.predict(wave, lambda: progress(i + .5, count))
        if previous is not None:
            result[:overlap] = previous * (1 - ramp) + result[:overlap] * ramp
        n = len(mix) - start if i == count - 1 else stride
        previous = result[stride:].copy()
        inst = result[:n]
        voice = mix[start:start+n] - inst
        if not np.isfinite(voice).all() or not np.isfinite(inst).all():
            raise ValueError('Non-finite samples')
        yield voice, inst
        progress(i + 1, count)


@contextmanager
def wav_writer(dest):
    args = ['ffmpeg', '-nostdin', '-v', 'error', '-f', 'f32le', '-ar', str(RATE), '-ac', '2',
            '-i', 'pipe:0', '-threads', '1', '-c:a', 'pcm_f32le', '-rf64', 'auto', '-n', str(dest)]
    with subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL) as encoder:
        with encoder.stdin as stream:
            yield stream
        if encoder.wait() != 0:
            raise OSError('Cannot write WAV')


def process(src, stage):
    if not src.is_file() or not stage.is_dir():
        raise ValueError('Missing source or staging directory')
    notify('UVR · Подготавливаем стереозвук')
    raw = stage / 'mix.f32'
    subprocess.run(['ffmpeg', '-nostdin', '-v', 'error', '-xerror', '-protocol_whitelist', 'file,pipe',
                    '-threads', '1', '-i', str(src), '-map', '0:a:0', '-vn', '-ac', '2', '-ar', str(RATE),
                    '-c:a', 'pcm_f32le', '-f', 'f32le', '-n', str(raw)], check=True)
    total = raw.stat().st_size
    if not total or total % 8:
        raise ValueError('Broken audio')
    space = os.statvfs(stage)
    if 2 * total + 65536 > space.f_bavail * space.f_frsize:
        raise OSError('No room for WAVs')
    mix = np.memmap(raw, mode='r', dtype='<f4', shape=(total // 8, 2))
    notify('UVR · Загружаем модель Inst HQ 3')
    model = Instrumental()
    started = time.monotonic()

    def progress(step, count):
        text = 'UVR · Отделяем вокал от инструментала'
        if 0 < step < count:
            eta = int((time.monotonic() - started) * (count - step) / step)
            text += f' · осталось ≈ {eta // 60}:{eta % 60:02}'
        notify(text, step / count)

    progress(0, 1)
    with wav_writer(stage / 'vocals.wav') as v, wav_writer(stage / 'instrumental.wav') as b:
        for voice, inst in separate(mix, model, progress):
            v.write(voice.tobytes())
            b.write(inst.tobytes())
    del mix
    raw.unlink()
    print(json.dumps({'frames': total // 8}), flush=True)


if __name__ == '__main__':
    process(Path(sys.argv[1]), Path(sys.argv[2]))
