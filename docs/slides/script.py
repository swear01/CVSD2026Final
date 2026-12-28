"""../talk/narration.txt and timing.js -> script.tex: \\script{<scene>} is the spoken text, with its time in a 9:30 talk."""
import json, re
timing = json.loads(open('../talk/timing.js').read().split('=', 1)[1].rstrip(';\n')); k = 570 / sum(s['dur'] for s in timing)
clock = lambda s: f'{int(s * k // 60)}:{int(s * k % 60):02d}'
start, t = {}, 0
for s in timing: start[s['id']] = f"{clock(t)}--{clock(t + s['dur'])}"; t += s['dur']
with open('script.tex', 'w') as f:
    f.write('% made by script.py from ../talk/narration.txt\n\\newcommand{\\at}[1]{\\textbf{\\csname at@#1\\endcsname}\\par\\medskip}\n\\newcommand{\\script}[1]{\\at{#1}\\csname script@#1\\endcsname}\n')
    for block in re.split(r'^# ', open('../talk/narration.txt').read(), flags=re.M)[1:]:
        head, body = block.split('\n', 1); sid = head.split('|')[0].strip()
        text = re.sub(r'\{\w+\}', '', body.strip()).replace('%', '\\%').replace('\n', '\\par\\smallskip\n')
        size = 7 if len(text) > 1100 else None      # a note page holds about 1100 characters in the normal size
        if size: text = f'\\fontsize{{{size}}}{{{size * 1.2:.1f}}}\\selectfont ' + text + '\\par'
        f.write(f'\\expandafter\\def\\csname at@{sid}\\endcsname{{{start[sid]}}}\n\\expandafter\\def\\csname script@{sid}\\endcsname{{{text}}}\n')
