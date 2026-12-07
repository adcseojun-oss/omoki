# 오목이 효과음(새 소리) 만들기 - 직접 합성해서 저작권 걱정 없음
# 사용법: python3 tools/make_sounds.py <출력폴더>
import os, sys, wave
import numpy as np

SR = 44100
rng = np.random.default_rng(7)


def chirp(dur, f0, f1, curve=1.0, vib=0.0, vibf=40.0, amp=1.0, bright=0.25):
    """짧은 새 울음 한 번: f0 -> f1 로 미끄러지는 소리 + 살짝 떨림"""
    n = int(SR * dur)
    t = np.arange(n) / SR
    x = (t / dur) ** curve
    f = f0 + (f1 - f0) * x
    f = f * (1 + vib * np.sin(2 * np.pi * vibf * t))
    ph = 2 * np.pi * np.cumsum(f) / SR
    s = np.sin(ph) + bright * np.sin(2 * ph) + 0.08 * np.sin(3 * ph)
    a = int(n * 0.12)
    env = np.ones(n)
    env[:a] = np.sin(np.linspace(0, np.pi / 2, a)) ** 2
    env[a:] = np.exp(-np.linspace(0, 3.2, n - a))
    return s * env * amp


def silence(dur):
    return np.zeros(int(SR * dur))


def seq(*parts):
    return np.concatenate(parts)


def finish(sig, peak=0.55):
    sig = sig - np.mean(sig)
    # 아주 부드러운 고음 깎기(덜 날카롭게)
    k = np.array([0.25, 0.5, 0.25])
    sig = np.convolve(sig, k, mode='same')
    tail = silence(0.04)
    sig = np.concatenate([silence(0.01), sig, tail])
    return sig / (np.max(np.abs(sig)) + 1e-9) * peak


SOUNDS = {
    # 알림 (일정·할 일 시간): 짹짹
    'chirp_alert': lambda: seq(chirp(0.09, 4200, 2900, 0.7, 0.02), silence(0.06), chirp(0.10, 4400, 3000, 0.7, 0.02)),
    # 새 메일: 올라가는 '삐릿?'
    'chirp_mail': lambda: seq(chirp(0.06, 2800, 3300), silence(0.03), chirp(0.14, 2900, 4300, 1.6, 0.015, 30)),
    # 완료·저장: 도레미 올라가는 짧은 지저귐
    'chirp_done': lambda: seq(chirp(0.055, 2900, 3200), silence(0.025), chirp(0.055, 3300, 3700), silence(0.025), chirp(0.09, 3800, 4500, 0.6)),
    # 쓰다듬기·기분 좋음: 보드라운 트릴
    'chirp_happy': lambda: seq(*[p for i in range(6) for p in (chirp(0.045, 3600 + 60 * i, 3100 + 80 * i, 1.0, 0.0, 40, 0.75 + 0.05 * i, 0.15), silence(0.018))]),
    # 출근 인사: 짹 짹짹
    'chirp_hello': lambda: seq(chirp(0.11, 3200, 4200, 0.5, 0.02), silence(0.12), chirp(0.07, 4300, 3100), silence(0.04), chirp(0.08, 4300, 3000)),
    # 잘 안 됐을 때: 내려가는 '삐우'
    'chirp_oops': lambda: seq(chirp(0.10, 3000, 2600, 1.0, 0.0, 40, 0.8, 0.1), silence(0.05), chirp(0.18, 2700, 1900, 0.8, 0.01, 18, 0.8, 0.1)),
}


def write_wav(path, sig):
    pcm = (np.clip(sig, -1, 1) * 32767).astype('<i2')
    with wave.open(path, 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(pcm.tobytes())


if __name__ == '__main__':
    out = sys.argv[1] if len(sys.argv) > 1 else 'sounds'
    os.makedirs(out, exist_ok=True)
    for name, fn in SOUNDS.items():
        write_wav(os.path.join(out, name + '.wav'), finish(fn()))
        print(name)
