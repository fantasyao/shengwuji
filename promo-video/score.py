"""声物记宣传片配乐：96 BPM，D 大调，60 秒，拨弦 + 暖垫 + 木质感敲击。
全程序合成（无采样、无第三方录音）。镜头边界落在小节线上：
0 / 7.5 / 12.5 / 22.5 / 32.5 / 42.5 / 52.5 / 57.5（96 BPM 一小节 2.5s，共 24 小节）。
用法：uv run score.py --output assets/music.wav
"""
import argparse
import array
import math
import random
import shutil
import subprocess
import sys
import wave
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--output', type=Path, default=Path('assets/music.wav'))
args = parser.parse_args()
if not shutil.which('ffmpeg'):
    parser.error('需要 FFmpeg')

RATE = 48000
DURATION = 60.0
N = int(RATE * DURATION)
BPM = 96
BEAT = 60 / BPM          # 0.625s
BAR = BEAT * 4           # 2.5s
left = array.array('f', [0.0]) * N
right = array.array('f', [0.0]) * N
rng = random.Random(9611)


def hz(note):
    return 440 * 2 ** ((note - 69) / 12)


def add(start, dur, note, amp, kind='pluck', pan=0.0):
    """把一件乐器的单音叠加到立体声总线；越界部分裁掉，不会写坏数组。"""
    off = round(start * RATE)
    if off >= N or off + 1 < 0:
        return
    dur = min(dur, (N - off) / RATE)
    freq = hz(note)
    lg = math.sqrt((1 - pan) / 2)
    rg = math.sqrt((1 + pan) / 2)
    lp = 2 * math.pi * freq
    prev_noise = 0.0
    for j in range(int(dur * RATE)):
        t = j / RATE
        p = lp * t
        if kind == 'pad':
            env = min(1, t / .28) * min(1, max(0, (dur - t) / .55))
            v = (math.sin(p) + .12 * math.sin(2 * p + .1) + .05 * math.sin(3 * p)) * env * amp
        elif kind == 'bass':
            env = min(1, t / .01) * math.exp(-3.1 * t) * min(1, max(0, (dur - t) / .08))
            v = (math.sin(p) + .22 * math.sin(2 * p) + .06 * math.sin(3 * p)) * env * amp
        elif kind == 'wood':
            # 木质敲击：噪声瞬态 + 1.1k 附近共振，衰减极快
            env = min(1, t / .002) * math.exp(-46 * t)
            v = (rng.uniform(-1, 1) * .5 + math.sin(2 * math.pi * 1120 * t) * .5) * env * amp
        elif kind == 'shaker':
            # 沙锤：一阶差分噪声（近似高通）+ 极短包络
            x = rng.uniform(-1, 1)
            env = min(1, t / .004) * math.exp(-70 * t)
            v = (x - prev_noise) * .5 * env * amp
            prev_noise = x
        elif kind == 'kick':
            # 底鼓：48→54Hz 下滑正弦 + 瞬态，低而软
            phase = 2 * math.pi * (48 * t + 54 * .025 * (1 - math.exp(-t / .025)))
            env = min(1, t / .0015) * math.exp(-19 * t)
            v = (math.sin(phase) * .85 + rng.uniform(-1, 1) * .12 * math.exp(-140 * t)) * env * amp
        elif kind == 'bell':
            env = min(1, t / .004) * math.exp(-2.2 * t) * min(1, max(0, (dur - t) / .2))
            v = (math.sin(p) + .3 * math.sin(2.01 * p) + .12 * math.sin(3.02 * p)) * env * amp
        else:  # pluck：主角音色，拨弦/拇指琴感
            env = min(1, t / .004) * math.exp(-3.4 * t) * min(1, max(0, (dur - t) / .12))
            v = (math.sin(p) + .3 * math.sin(2 * p) * math.exp(-5 * t)
                 + .12 * math.sin(3 * p) * math.exp(-9 * t)) * env * amp
        left[off + j] += v * lg
        right[off + j] += v * rg


# 和声：Dmaj9 / Bm9 / Gmaj9 / Aadd9，两小节一个和弦，八小节循环。
CHORDS = {
    'D': [50, 57, 61, 64, 69],
    'Bm': [47, 54, 57, 61, 66],
    'G': [43, 50, 54, 57, 62],
    'A': [45, 52, 57, 59, 64],
}
CYCLE = ['D', 'D', 'Bm', 'Bm', 'G', 'G', 'A', 'A']

# 段落力度与配器：镜头 0/7.5/12.5/22.5/32.5/42.5/52.5/57.5
def section(bar):
    if bar <= 2:
        return {'gain': .62, 'pluck': .55, 'shaker': 0, 'wood': 0, 'kick': 0}
    if bar <= 4:
        return {'gain': .8, 'pluck': .8, 'shaker': .5, 'wood': 0, 'kick': .5}
    if bar <= 8:
        return {'gain': 1, 'pluck': 1, 'shaker': 1, 'wood': .8, 'kick': 1}
    if bar <= 12:
        return {'gain': .92, 'pluck': .9, 'shaker': 1, 'wood': 1.1, 'kick': .85}
    if bar <= 15:  # 离线：抽掉节奏组，留暖垫与低频，表达“安静、稳定”
        return {'gain': .76, 'pluck': .45, 'shaker': 0, 'wood': 0, 'kick': 0}
    if bar <= 16:
        return {'gain': .82, 'pluck': .7, 'shaker': .5, 'wood': .4, 'kick': .4}
    if bar <= 20:  # 笔记库：暖、干净
        return {'gain': .95, 'pluck': .95, 'shaker': .7, 'wood': .35, 'kick': .45}
    if bar <= 22:  # 复盘：重新给足律动
        return {'gain': 1, 'pluck': 1, 'shaker': 1, 'wood': 1, 'kick': 1}
    return {'gain': 1, 'pluck': .9, 'shaker': 0, 'wood': 0, 'kick': 0}


ARP = [1, 2, 3, 4, 3, 2, 1, 2]
for bar in range(23):
    start = bar * BAR
    cfg = section(bar)
    chord = CHORDS[CYCLE[bar % 8]]
    # 暖垫：整小节铺满，声部左右轻微展开
    for i, note in enumerate(chord[1:]):
        add(start, BAR + .35, note, .020 * cfg['gain'], 'pad', (i - 1.5) * .34)
    # 低音：每小节 1、3 拍
    add(start, .55, chord[0], .13 * cfg['gain'], 'bass')
    add(start + BEAT * 2, .45, chord[0] + (12 if bar % 4 == 3 else 0), .10 * cfg['gain'], 'bass')
    # 拨弦琶音：八分音符，奇偶小节换型，作为全片的主节奏
    steps = [0, 2, 3, 5, 6] if bar % 2 == 0 else [0, 1, 3, 4, 6, 7]
    for k, step in enumerate(ARP if bar % 2 == 0 else ARP[1:] + [ARP[0]]):
        if step not in steps:
            continue
        note = chord[step % len(chord)] + (12 if step >= 3 else 0)
        pan = -.24 if k % 2 == 0 else .26
        amp = (.075 if step % 2 == 0 else .055) * cfg['pluck']
        add(start + k * BEAT / 2, .85, note, amp, 'pluck', pan)
    # 木质感敲击：2、4 拍轻边击；物品清单段落加十六分反拍木鱼
    if cfg['wood']:
        for b in (1, 3):
            add(start + b * BEAT, .12, 0, .035 * cfg['wood'], 'wood', .1)
        if 9 <= bar <= 12:
            for b in (1, 3, 5, 7):
                add(start + (b + .5) * BEAT / 2, .08, 0, .016 * cfg['wood'], 'wood', -.2)
    # 沙锤：八分音符，弱拍给气声
    if cfg['shaker']:
        for s in range(8):
            add(start + s * BEAT / 2, .05, 0, (.012 if s % 2 else .018) * cfg['shaker'], 'shaker',
                .35 if s % 2 else -.35)
    # 底鼓：1、3 拍软起
    if cfg['kick']:
        for b in (0, 2):
            add(start + b * BEAT, .22, 0, .09 * cfg['kick'], 'kick')


def wood_special(start, amp, pan=0.0):
    add(start, .08, 0, amp, 'wood', pan)


def shaker_special(start, amp, pan=0.0):
    add(start, .05, 0, amp, 'shaker', pan)


def kick_special(start, amp):
    add(start, .22, 0, amp, 'kick')


# 旋律：短句，只在品牌、笔记库、复盘进；不复述台词语调，留白给旁白与音效。
MELODY = [
    # 品牌页（7.5 起）：A4 C#5 D5
    (7.62, 1.6, 69, .085), (8.36, 1.5, 73, .078), (9.12, 2.2, 74, .09),
    # 悬浮窗（12.5 起）：F#5 E5 D5
    (15.05, 1.4, 78, .07), (15.9, 1.4, 76, .065), (16.75, 1.8, 74, .072),
    # 笔记库（42.5 起）：D5 F#5 A5 上行
    (43.75, 1.5, 74, .082), (44.62, 1.5, 78, .078), (45.5, 2.4, 81, .085),
    # 复盘（52.5 起）：三拍上行，和三次卡片落位错开半拍
    (52.5, 1.2, 74, .075), (53.44, 1.2, 76, .072), (54.38, 1.6, 78, .08),
]
for t, d, note, a in MELODY:
    add(t, d, note, a, 'bell', .08)

# 收尾（57.5 起）：D 大调主和弦长音 + 58.2 的品牌落点音型
for t, d, note, a in [(57.5, 2.6, 74, .06), (57.5, 2.8, 69, .05), (58.2, 1.5, 81, .07),
                      (58.55, 1.3, 78, .05), (58.2, 2.2, 62, .04)]:
    add(t, d, note, a, 'bell' if note >= 74 else 'pad', .12)
# 最后一小节的和声垫，留出自然衰减
for i, note in enumerate(CHORDS['D']):
    add(57.5, 2.6, note, .024, 'pad', (i - 2) * .3)
add(57.5, 1.2, 38, .1, 'bass')


def save(path):
    pcm = array.array('h')
    for i in range(N):
        t = i / RATE
        # 开头 30ms 防爆音，结尾 1.6s 自然收束（与混音阶段的 0.5s 淡出不冲突）
        env = min(1, t / .03) * min(1, max(0, (DURATION - t) / 1.6))
        l = max(-.97, min(.97, left[i] * env))
        r = max(-.97, min(.97, right[i] * env))
        pcm.append(int(l * 32767))
        pcm.append(int(r * 32767))
    if sys.byteorder != 'little':
        pcm.byteswap()
    with wave.open(str(path), 'wb') as f:
        f.setnchannels(2)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(pcm.tobytes())


raw = Path('.build/score-raw.wav')
raw.parent.mkdir(parents=True, exist_ok=True)
save(raw)
args.output.parent.mkdir(parents=True, exist_ok=True)
subprocess.run(['ffmpeg', '-y', '-v', 'error', '-i', str(raw),
                '-af', 'loudnorm=I=-17.5:TP=-2:LRA=8', '-ar', str(RATE), str(args.output)], check=True)
print(f'已生成 {args.output}：{DURATION:.0f}s / {BPM} BPM / D 大调 / 立体声')
