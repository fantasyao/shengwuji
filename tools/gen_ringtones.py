# 内置闹钟铃声合成脚本（2026-11-08 B+C 方案的 C：内置 4 个短铃声）
#
# 用法：uv run tools/gen_ringtones.py
# 输出：assets/ringtone/{classic,chime,rise,pulse}.wav（22050Hz 单声道 16bit）
#
# 设计约束：
# - 循环友好：AlarmReceiver 的 MediaPlayer isLooping=true 循环播放，波形首尾
#   都落在静音/零交叉附近，拼接处不炸耳
# - 每个发声段 5ms 淡入淡出防爆音（方波起停会咔哒）
# - 全部正弦/衰减谐波合成，无版权问题
"""生成内置闹钟铃声 WAV。"""
import math
import os
import struct
import wave

SR = 22050
OUT_DIR = os.path.join(os.path.dirname(__file__), "..", "assets", "ringtone")


def write_wav(name: str, samples: list[float]) -> None:
    path = os.path.normpath(os.path.join(OUT_DIR, name))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with wave.open(path, "w") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        frames = b"".join(
            struct.pack("<h", int(max(-1.0, min(1.0, s)) * 32767)) for s in samples
        )
        w.writeframes(frames)
    print(f"✅ {path} ({len(samples) / SR:.1f}s)")


def tone(freq: float, dur: float, vol: float = 1.0, attack: float = 0.005,
         decay_tail: float = 0.0) -> list[float]:
    """单频正弦段：attack 秒淡入；decay_tail>0 时整体指数衰减（钟声用）。"""
    n = int(SR * dur)
    out = []
    for i in range(n):
        t = i / SR
        env = vol
        if decay_tail > 0:
            env *= math.exp(-t / decay_tail)
        # 淡入/淡出各 5ms 防爆音
        fade = min(1.0, t / attack if attack > 0 else 1.0)
        fade = min(fade, min(1.0, (dur - t) / 0.005))
        out.append(env * fade * math.sin(2 * math.pi * freq * t))
    return out


def silence(dur: float) -> list[float]:
    return [0.0] * int(SR * dur)


def mix_at(base: list[float], add: list[float], at_sec: float) -> None:
    """把 add 原地叠加到 base 的 at_sec 处（超出截断），钟声和弦用。"""
    start = int(SR * at_sec)
    for i, s in enumerate(add):
        if start + i < len(base):
            base[start + i] += s


def main() -> None:
    # 1. classic 经典滴滴：880/988Hz 交替短促双响，4 秒循环
    samples: list[float] = []
    for cycle in range(2):
        samples += tone(880, 0.16, 0.55) + silence(0.09)
        samples += tone(880, 0.16, 0.55) + silence(0.34)
        samples += tone(988, 0.16, 0.55) + silence(0.09)
        samples += tone(988, 0.16, 0.55) + silence(0.66)
    write_wav("classic.wav", samples)

    # 2. chime 清脆风铃：E6/G6/B6/E7 分解和弦钟声（指数衰减），4 秒循环
    buf = silence(4.0)
    for i, freq in enumerate((1318.5, 1568.0, 1975.5, 2637.0)):  # E6 G6 B6 E7
        mix_at(buf, tone(freq, 1.4, 0.30, decay_tail=0.35), i * 0.45)
    write_wav("chime.wav", buf)

    # 3. rise 渐强晨光：440→880Hz 缓升滑音 + 轻微颤音，音量 2 秒渐强后保持，5 秒
    n = int(SR * 5.0)
    buf = []
    for i in range(n):
        t = i / SR
        progress = min(1.0, t / 2.0)
        freq = 440 + 440 * progress
        vibrato = 1 + 0.004 * math.sin(2 * math.pi * 5 * t)
        env = 0.15 + 0.55 * progress
        fade = min(1.0, t / 0.01, (5.0 - t) / 0.05)
        buf.append(env * fade * math.sin(2 * math.pi * freq * vibrato * t))
    write_wav("rise.wav", buf)

    # 4. pulse 轻快节拍：1318Hz 三连短脉冲为一组，两组间留呼吸，4 秒循环
    buf = []
    for group in range(3):
        for _ in range(3):
            buf += tone(1318.5, 0.08, 0.5) + silence(0.08)
        buf += silence(1.0)
    write_wav("pulse.wav", buf)


if __name__ == "__main__":
    main()
