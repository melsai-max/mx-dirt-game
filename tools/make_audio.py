"""Synthesised sound, no samples: python3 tools/make_audio.py"""
import numpy as np, wave
SR = 22050
rng = np.random.default_rng(3)
def save(name, x):
    x = np.clip(x / np.abs(x).max() * 0.85, -1, 1)
    with wave.open(f"audio/{name}.wav", "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((x * 32767).astype("<i2").tobytes())
def loop_filter(x, lo, hi):
    f = np.fft.rfft(x); q = np.fft.rfftfreq(len(x), 1 / SR)
    return np.fft.irfft(f * (q > lo) / (1 + (q / hi) ** 4), len(x))
def engine(name, rpm, pipe, punch):
    """A four-stroke single at one rpm: one exhaust pulse every two revolutions through a pipe
    that rings at `pipe` Hz, a continuous mechanical whine and intake roar. Loops seamlessly."""
    f_fire = rpm / 120.0
    cycles = max(8, int(round(1.2 * f_fire)))
    n = int(round(cycles / f_fire * SR))
    x = np.zeros(n)
    L = min(n // 2, int(SR * 0.09))
    t = np.arange(L) / SR
    for i in range(cycles):
        a = punch * (1 + 0.10 * rng.standard_normal())
        start = int((i + 0.02 * rng.standard_normal()) * n / cycles)
        p = a * np.exp(-t * (pipe * 0.9)) * (np.sin(2*np.pi*pipe*t) + .6*np.sin(2*np.pi*2.02*pipe*t + .5) + .35*np.sin(2*np.pi*3.1*pipe*t))
        p += a * .5 * np.exp(-t * 220) * rng.standard_normal(L)
        idx = (start + np.arange(L)) % n
        x[idx] += p
    tt = np.arange(n) / SR
    f0 = rpm / 60.0
    whine = sum(np.sin(2*np.pi*f0*k*tt + k) * (0.08 / k) for k in (6, 9, 12, 18))
    roar = loop_filter(rng.standard_normal(n), 220, 1100) * 0.35
    y = loop_filter(x, 30, 3200) + whine + roar
    save(name, np.tanh(y * 1.4))

# the 250: a crisp single with a short pipe; the 750: a big-bore with a deep pipe and a heavy punch
for cls, pipe, punch in (("250", 118, 1.0), ("750", 72, 1.6)):
    engine(f"engine{cls}_lo", 1800, pipe, punch)
    engine(f"engine{cls}_mid", 5500, pipe, punch * 0.9)
    engine(f"engine{cls}_hi", 9500, pipe, punch * 0.8)
save("wind", loop_filter(rng.standard_normal(SR * 2), 60, 700))
save("engine", loop_filter(rng.standard_normal(SR), 60, 700))   # legacy name, unused
n = SR
save("dirt", loop_filter(rng.standard_normal(n), 250, 1500))
t = np.arange(int(SR * .35)) / SR
save("thud", np.exp(-t*14)*np.sin(2*np.pi*(70*t-45*t*t)) + .25*np.exp(-t*30)*rng.standard_normal(len(t)))
