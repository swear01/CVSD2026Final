#!/usr/bin/env python3
"""narration.txt -> audio/<scene>.mp3 and timing.js (cue and caption times).

Runs locally with Kokoro-82M (Apache-2.0). Only scenes whose text changed are spoken again.
  uv venv -p 3.12 /var/tmp/kokoro && uv pip install -p /var/tmp/kokoro kokoro soundfile pip torch==2.8.0
  /var/tmp/kokoro/bin/python say.py
Needs ffmpeg."""
import hashlib, json, os, re, subprocess, sys
os.environ.setdefault('OMP_NUM_THREADS', '4')      # with all cores of a busy machine, the threads only wait for each other
import numpy as np

os.chdir(os.path.dirname(os.path.abspath(__file__)))
VOICE, SPEED, SR = 'am_michael', 1.45, 24000
GAP, TAIL, PAUSE = 0.35, 0.7, 0.13                     # seconds of silence between paragraphs, after a scene, between sentences
SAY = {'SRAMs': '[SRAMs](/ˈɛsɹˌæmz/)', 'SRAM': '[SRAM](/ˈɛsɹˌæm/)', 'DPs': 'D Ps', 'DP': 'D P',
       'RTL': 'R T L', 'LVS': 'L V S', '055': 'zero five five', 'netlist': 'net list', 'GDPx': 'G D P X', 'SemiAnalysis': 'Semi Analysis'}

def spoken(t):
    return re.sub(r'\b(' + '|'.join(SAY) + r')\b', lambda m: SAY[m[1]], t)

def captions(words):
    """Group [text, start, end] words into caption lines, broken at sentence ends or, when long, at commas."""
    out, cur = [], []
    for w, nxt in zip(words, words[1:] + [['', 0, 0]]):
        cur.append(w); n = len(' '.join(x[0] for x in cur))
        if w[0][-1] in '.?!' or (w[0][-1] in ',:' and n > 45) or (n > 72 and not nxt[0][:1].isdigit()):
            out.append(cur); cur = []
    if cur: out.append(cur)
    return join_short([[round(c[0][1], 2), round(c[-1][2], 2), ' '.join(x[0] for x in c)] for c in out])

def join_short(caps):
    """No line with only the last word or two of a sentence."""
    out = []
    for c in caps:
        if out and len(c[2]) < 19 and c[2][0].islower() and len(out[-1][2]) + len(c[2]) < 96:
            out[-1] = [out[-1][0], c[1], out[-1][2] + ' ' + c[2]]
        else: out.append(c)
    return out

old = {}
if os.path.exists('timing.js'):
    old = {s['id']: s for s in json.loads(open('timing.js').read().split('=', 1)[1].rstrip(';\n'))}
def write(scenes):
    with open('timing.js', 'w') as f: f.write('window.TIMING = ' + json.dumps(scenes, ensure_ascii=False, indent=0) + ';\n')

pipe, res = None, []
for block in re.split(r'^# ', open('narration.txt').read(), flags=re.M)[1:]:
    head, body = block.split('\n', 1)
    sid, title = [x.strip() for x in head.split('|')]
    key = hashlib.sha1(repr((body.strip(), VOICE, SPEED, GAP, TAIL, PAUSE, sorted(SAY.items()))).encode()).hexdigest()[:12]
    if old.get(sid, {}).get('key') == key and os.path.exists(f'audio/{sid}.mp3'):
        res.append({**old[sid], 'title': title}); continue
    if pipe is None:
        from kokoro import KPipeline
        pipe = KPipeline(lang_code='a', repo_id='hexgrad/Kokoro-82M')
    audio, words, cues, pos = [], [], {}, 0.0
    for par in filter(None, body.strip().split('\n')):
        for part in re.findall(r'\{\w+\}[^{]*|[^{]+', par):     # one chunk per cue, so a cue starts exactly at its audio
            m = re.match(r'\{(\w+)\}', part); text = part[m.end():].strip() if m else part.strip()
            if m and m[1].isdigit(): d = int(SR * int(m[1]) / 1000); audio.append(np.zeros(d)); pos += d / SR      # {600}: 600 ms of silence
            elif m: cues[m[1]] = round(pos, 3)
            if not text: continue
            for sent in re.split(r'(?<=[.?!])\s+(?=[A-Z0-9])', text):
                a = np.concatenate([r.audio.numpy() for r in pipe(spoken(sent), voice=VOICE, speed=SPEED)])
                on = np.flatnonzero(np.abs(a) > 0.004); a = a[max(0, on[0] - 1200): on[-1] + 2400]
                d, ws = len(a) / SR, sent.split()
                wt = np.cumsum([0] + [len(spoken(w)) + 2 for w in ws]) / sum(len(spoken(w)) + 2 for w in ws) * d
                words += [[w, pos + wt[i], pos + wt[i + 1]] for i, w in enumerate(ws)]
                audio += [a, np.zeros(int(SR * PAUSE))]; pos += d + int(SR * PAUSE) / SR
        audio.append(np.zeros(int(SR * GAP))); pos += int(SR * GAP) / SR
    audio.append(np.zeros(int(SR * TAIL))); pos += int(SR * TAIL) / SR
    pcm = (np.clip(np.concatenate(audio), -1, 1) * 32767).astype('<i2').tobytes()
    subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-f', 's16le', '-ar', str(SR), '-ac', '1', '-i', '-',
                    '-af', 'loudnorm=I=-17:TP=-2:LRA=7', '-ar', '44100', '-b:a', '80k', f'audio/{sid}.mp3'], input=pcm, check=True)
    res.append({'id': sid, 'title': title, 'dur': round(pos, 3), 'cues': cues, 'caps': captions(words), 'key': key})
    write(res + [s for s in old.values() if s['id'] not in {r['id'] for r in res}])      # so that a stopped run can go on
    print(sid, round(pos, 1), 's', flush=True)
write(res)
t = sum(s['dur'] for s in res); print(f'total {int(t // 60)}:{t % 60:04.1f}')
