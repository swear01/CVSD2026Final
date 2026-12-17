#!/usr/bin/env python3
"""Convert the restricted Markdown of team055_report.md to LaTeX (no pandoc on the hosts)."""
import re, sys

UNI = {'×': r'$\times$', '−': r'$-$', '≤': r'$\le$', '≥': r'$\ge$', '→': r'$\rightarrow$',
       '↔': r'$\leftrightarrow$', 'µ': r'$\mu$', '²': r'$^2$', '¹': r'$^1$', '⌈': r'$\lceil$',
       '⌉': r'$\rceil$', '⌊': r'$\lfloor$', '⌋': r'$\rfloor$', '·': r'$\cdot$', '–': '--', '—': '---',
       '~': r'\textasciitilde{}'}

def esc(t):
    t = t.replace('\\', r'\textbackslash{}')
    for c in '&%$#_{}':
        t = t.replace(c, '\\' + c)
    t = t.replace('^', r'\^{}')
    t = t.replace('¹¹', r'$^{11}$')
    for k, v in UNI.items():
        t = t.replace(k, v)
    return t.replace('$$', '')

def inline(t):
    out, parts = [], re.split(r'(`[^`]*`)', t)
    for p in parts:
        if p.startswith('`') and p.endswith('`') and len(p) > 1:
            out.append(r'\texttt{' + esc(p[1:-1]) + '}')
            continue
        p = esc(p)
        p = re.sub(r'\*\*(.+?)\*\*', r'\\textbf{\1}', p)
        p = re.sub(r'\*(.+?)\*', r'\\emph{\1}', p)
        out.append(p)
    return ''.join(out)

def table(rows):
    cells = [[c.strip() for c in r.strip().strip('|').split('|')] for r in rows]
    head, body = cells[0], cells[2:]
    n = len(head)
    spec = 'l' * (n - 1) + 'X' if n > 2 else r'p{0.36\linewidth}X'
    o = [r'\begin{center}\small\begin{tabularx}{\linewidth}{' + spec + '}', r'\toprule',
         ' & '.join(r'\textbf{' + inline(h) + '}' for h in head) + r' \\', r'\midrule']
    o += [' & '.join(inline(c) for c in r) + r' \\' for r in body]
    o += [r'\bottomrule', r'\end{tabularx}\end{center}']
    return '\n'.join(o)

def main(src, dst):
    lines = open(src, encoding='utf-8').read().split('\n')
    meta = {}
    if lines[0] == '---':
        end = lines.index('---', 1)
        for l in lines[1:end]:
            k, v = l.split(':', 1)
            meta[k.strip()] = v.strip().strip('"')
        lines = lines[end + 1:]
    o = [r'\documentclass[11pt]{article}', r'\usepackage[a4paper,margin=2.2cm]{geometry}',
         r'\usepackage[T1]{fontenc}', r'\usepackage[utf8]{inputenc}', r'\usepackage{lmodern}',
         r'\usepackage{graphicx,booktabs,tabularx,float,caption,enumitem}',
         r'\usepackage[hidelinks]{hyperref}', r'\setlist{itemsep=1pt,topsep=3pt}',
         r'\setlength{\parskip}{4pt}\setlength{\parindent}{0pt}',
         r'\title{' + inline(meta.get('title', '')) + '}',
         r'\author{team055}', r'\date{\small ' + inline(meta.get('note', '')) + '}',
         r'\begin{document}', r'\sloppy', r'\maketitle']
    i, inlist = 0, False
    while i < len(lines):
        l = lines[i]
        if inlist and not l.startswith('- '):
            o.append(r'\end{itemize}'); inlist = False
        if l.startswith('# '):
            o.append(r'\section*{' + inline(l[2:]) + '}')
        elif l.startswith('## '):
            o.append(r'\subsection*{' + inline(l[3:]) + '}')
        elif l.startswith('|'):
            rows = []
            while i < len(lines) and lines[i].startswith('|'):
                rows.append(lines[i]); i += 1
            o.append(table(rows)); continue
        elif m := re.match(r'!\[(.*)\]\((.*)\)', l):
            o += [r'\begin{figure}[H]\centering', r'\includegraphics[width=0.6\linewidth]{' + m.group(2) + '}',
                  r'\caption{' + inline(m.group(1)) + '}', r'\end{figure}']
        elif l.startswith('- '):
            if not inlist:
                o.append(r'\begin{itemize}'); inlist = True
            o.append(r'\item ' + inline(l[2:]))
        elif l.strip() == '':
            o.append('')
        else:
            o.append(inline(l))
        i += 1
    if inlist:
        o.append(r'\end{itemize}')
    o.append(r'\end{document}')
    open(dst, 'w', encoding='utf-8').write('\n'.join(o) + '\n')

if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])
