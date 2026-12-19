"""Key sounds built the way a key makes them: several tiny impacts, each shaking many short-lived plastic resonances."""
import sys, wave
import numpy as np

SR = 44100


def modes(rng, hits, low, high, count, q, tilt, length):
    """Impacts (time, strength, hardness in s) through a bank of damped, unevenly spaced resonances."""
    n = int(length * SR)
    t = np.arange(n) / SR
    out = np.zeros(n)
    freq = np.exp(rng.uniform(np.log(low), np.log(high), count))
    amp = rng.normal(0, 1, count) * (freq / 1500.0) ** tilt
    for at, strength, hard in hits:
        i = int(at * SR)
        tt = t[: n - i]
        burst = np.zeros(n - i)
        for f, a in zip(freq, amp):
            decay = q / (np.pi * f) * rng.uniform(0.7, 1.3)
            soft = np.exp(-((f * hard) ** 2))  # A softer blow shakes less of the high end.
            burst += a * soft * np.sin(2 * np.pi * f * tt + rng.uniform(0, 6.28)) * np.exp(-tt / decay)
        ramp = min(len(burst), int(0.0004 * SR))
        burst[:ramp] *= np.linspace(0, 1, ramp)
        out[i:] += strength * burst / np.sqrt(count)
    return out


def noise(rng, at, length, low, high, decay, total):
    """A breath of filtered noise: plastic rubbing and the air it moves."""
    n = int(total * SR)
    x = rng.normal(0, 1, n)
    spec = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1 / SR)
    spec *= 1 / (1 + (low / np.maximum(f, 1)) ** 4) / (1 + (f / high) ** 4)
    x = np.fft.irfft(spec, n)
    x /= np.sqrt(np.mean(x ** 2)) + 1e-9
    i = int(at * SR)
    env = np.zeros(n)
    env[i:] = np.exp(-np.arange(n - i) / SR / decay)
    ramp = int(0.0003 * SR)
    env[i:i + ramp] *= np.linspace(0, 1, ramp)
    return x * env


def room(rng, x, level, time):
    """The desk and the hollow case: a short, quiet, darkening tail."""
    n = int(time * SR)
    t = np.arange(n) / SR
    ir = rng.normal(0, 1, n) * np.exp(-t / (time / 5))
    ir = np.convolve(ir, np.ones(9) / 9, 'same')
    ir[: int(0.003 * SR)] = 0
    ir /= np.sqrt(np.sum(ir ** 2))
    wet = np.convolve(x, ir)[: len(x)]
    return x + level * wet


KINDS = {
    # Share of the energy in each part: body, clack, scrape, thud; click is the clicky switch's own snap before landing.
    'A2-softer': dict(body=(480, 1500), bq=5, clack=(2000, 6500), cq=14, hard=0.00005, mix=(0.22, 0.52, 0.11, 0.12), click=0.48, room=0.17),
}


def unit(x):
    return x / (np.sqrt(np.sum(x ** 2)) + 1e-9)


def key(kind, seed, down, wide):
    k = KINDS[kind]
    total = 0.13
    rng = np.random.default_rng(1000 + seed)       # The key's own body: the same each time it's pressed.
    take = np.random.default_rng(seed * 7 + (3 if down else 5))
    s = (0.74 if wide else 1.0) * (1 if down else 1.2) * rng.uniform(0.94, 1.06)
    body, clack, scrape, thud = (np.sqrt(v) for v in k['mix'])
    start = 0.012 if down and k['click'] else 0.0
    if down:
        hits = [(start, 1, k['hard']), (start + 0.0017 + take.uniform(0, 0.0012), 0.5, k['hard'] * 1.2),
                (start + 0.0060 + take.uniform(0, 0.002), 0.2, k['hard'] * 1.4)]
    else:
        hits = [(0, 1, k['hard']), (0.0022 + take.uniform(0, 0.001), 0.4, k['hard'])]
    out = body * unit(modes(rng, hits, k['body'][0] * s, k['body'][1] * s, 26, k['bq'], 0, total))
    out += clack * unit(modes(rng, hits, k['clack'][0] * s, k['clack'][1] * s, 60, k['cq'], 0, total))
    out += scrape * unit(noise(take, start, 0, 1500, 8000, 0.0035, total))
    if down:
        out += thud * unit(modes(rng, [(start, 1, 0.0004)], 150 * s, 320 * s, 5, 3, 0, total))
        if k['click']:
            out += k['click'] * unit(modes(rng, [(0.0, 1, 0.00002), (0.0012, 0.5, 0.00002)], 2800, 9000, 40, 14, 0, total))
        if wide:  # The stabiliser wire's rattle.
            out += 0.35 * unit(modes(rng, [(start + 0.004, 1, 0.00004), (start + 0.0105, 0.6, 0.00004)], 2200, 5600, 24, 16, 0, total))
    out = room(take, unit(out), k['room'], 0.07)
    fade = int(0.02 * SR)
    out[-fade:] *= np.linspace(1, 0, fade)
    out = unit(out) * 4.2
    return np.tanh(out * 1.1) / 1.1 * (1.0 if down else 0.45)


def save(path, x):
    with wave.open(path, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((np.clip(x, -1, 1) * 32767).astype('<i2').tobytes())


if __name__ == '__main__':
    # The order KeyClack.swift reads them in. Usage: keys.py Texel/Resources/KeyClack.wav
    save(sys.argv[1], np.concatenate([key('A2-softer', p + (50 if wide else 0), down, wide)
                                      for p in range(7) for down in (True, False) for wide in (False, True)]))
