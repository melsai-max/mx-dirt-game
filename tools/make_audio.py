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
# single cylinder: 40 firing pulses per loop, each slightly different
n = SR; k = 40; x = np.zeros(n)
for i in range(k):
    t = np.arange(n // 12) / SR
    a = 1 + 0.12 * rng.standard_normal()
    p = a * np.exp(-t * 95) * (np.sin(2*np.pi*82*t) + .7*np.sin(2*np.pi*171*t+.4) + .45*np.sin(2*np.pi*330*t))
    p += a * .35 * np.exp(-t * 160) * rng.standard_normal(len(t))
    x[(int(i * n / k) + np.arange(len(t))) % n] += p
save("engine", np.tanh(loop_filter(x, 40, 2600) * 1.6))
save("dirt", loop_filter(rng.standard_normal(n), 250, 1500))
t = np.arange(int(SR * .35)) / SR
save("thud", np.exp(-t*14)*np.sin(2*np.pi*(70*t-45*t*t)) + .25*np.exp(-t*30)*rng.standard_normal(len(t)))
