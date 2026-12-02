#!/usr/bin/env python3
"""nooverlap.py <gds> [--sram-gds REF.gds] [--macro NAME] [--std] [--json]
   nooverlap.py --fp SCE.fp.gz [--w 287.51 --h 241.93]   (DB-only packages)

Q25 gate (COOL #986524): SRAM macro （原文略，見課程討論區 #986524）
GDS. Pure-python GDSII reader (no gdstk/klayout needed).

* The extent of a macro is the bbox of ALL geometry (BOUNDARY/PATH/BOX, all
  layers, recursively through SREF/AREF); TEXT is ignored (zero-area labels).
* If the macro structure in <gds> is a stub/empty, --sram-gds supplies the
  true extent (TA sram_1024x8_t13.gds).
* Every SREF/AREF of the macro anywhere in the hierarchy is flattened to
  top-cell coordinates and checked pairwise (strict overlap, abutment OK).
* --std also checks macro extents against every other leaf instance's
  extent (std cells / fillers / vias cells) and reports intrusions (warning
  unless --std-fail).

Exit 0 = no SRAM-SRAM overlap; 1 = overlap; 2 = usage/parse error.
"""
import argparse
import json
import math
import struct
import sys

REC = {0x00: 'HEADER', 0x01: 'BGNLIB', 0x02: 'LIBNAME', 0x03: 'UNITS',
       0x04: 'ENDLIB', 0x05: 'BGNSTR', 0x06: 'STRNAME', 0x07: 'ENDSTR',
       0x08: 'BOUNDARY', 0x09: 'PATH', 0x0A: 'SREF', 0x0B: 'AREF',
       0x0C: 'TEXT', 0x0D: 'LAYER', 0x0E: 'DATATYPE', 0x0F: 'WIDTH',
       0x10: 'XY', 0x11: 'ENDEL', 0x12: 'SNAME', 0x13: 'COLROW',
       0x1A: 'STRANS', 0x1B: 'MAG', 0x1C: 'ANGLE', 0x21: 'PATHTYPE',
       0x2D: 'BOX', 0x30: 'BGNEXTN', 0x31: 'ENDEXTN'}


def real8(b):
    v = struct.unpack('>Q', b)[0]
    if v == 0:
        return 0.0
    sign = -1.0 if v >> 63 else 1.0
    exp = ((v >> 56) & 0x7F) - 64
    mant = (v & 0x00FFFFFFFFFFFFFF) / float(1 << 56)
    return sign * mant * (16.0 ** exp)


def records(data):
    i, n = 0, len(data)
    while i + 4 <= n:
        ln, rt, dt = struct.unpack('>HBB', data[i:i + 4])
        if ln < 4:
            break
        yield rt, data[i + 4:i + ln]
        i += ln


class Lib:
    def __init__(self, path):
        with open(path, 'rb') as f:
            data = f.read()
        self.db_in_um = 1e-3
        self.cells = {}   # name -> dict(geom=[(layer,x0,y0,x1,y1)], refs=[...])
        self.order = []
        cur = el = None
        for rt, body in records(data):
            name = REC.get(rt)
            if name == 'UNITS':
                uu, mu = real8(body[:8]), real8(body[8:16])
                self.db_in_um = mu / 1e-6
            elif name == 'BGNSTR':
                cur = {'geom': [], 'refs': []}
            elif name == 'STRNAME':
                sname = body.rstrip(b'\0').decode()
                self.cells[sname] = cur
                self.order.append(sname)
            elif name == 'ENDSTR':
                cur = None
            elif name in ('BOUNDARY', 'PATH', 'BOX', 'SREF', 'AREF', 'TEXT'):
                el = {'k': name, 'layer': None, 'w': 0, 'strans': 0,
                      'mag': 1.0, 'ang': 0.0}
            elif el is None:
                continue
            elif name == 'LAYER':
                el['layer'] = struct.unpack('>h', body[:2])[0]
            elif name == 'WIDTH':
                el['w'] = abs(struct.unpack('>i', body[:4])[0])
            elif name == 'SNAME':
                el['sname'] = body.rstrip(b'\0').decode()
            elif name == 'STRANS':
                el['strans'] = struct.unpack('>H', body[:2])[0]
            elif name == 'MAG':
                el['mag'] = real8(body[:8])
            elif name == 'ANGLE':
                el['ang'] = real8(body[:8])
            elif name == 'COLROW':
                el['cr'] = struct.unpack('>hh', body[:4])
            elif name == 'XY':
                k = len(body) // 4
                el['xy'] = struct.unpack('>%di' % k, body[:4 * k])
            elif name == 'ENDEL':
                self._close(cur, el)
                el = None
        self.top = self._tops()
        self._bb = {}

    def _close(self, cur, el):
        if cur is None or 'xy' not in el:
            return
        k = el['k']
        xy = el['xy']
        if k in ('BOUNDARY', 'BOX', 'PATH'):
            xs, ys = xy[0::2], xy[1::2]
            h = el['w'] / 2.0 if k == 'PATH' else 0.0
            cur['geom'].append((el['layer'], min(xs) - h, min(ys) - h,
                                max(xs) + h, max(ys) + h))
        elif k in ('SREF', 'AREF'):
            cur['refs'].append(el)

    def _tops(self):
        used = {r['sname'] for c in self.cells.values() for r in c['refs']}
        tops = [n for n in self.order if n not in used]
        return tops

    def bbox(self, name, seen=()):
        """bbox (db units) of all geometry in cell incl. children; None if empty."""
        if name in self._bb:
            return self._bb[name]
        c = self.cells.get(name)
        if c is None or name in seen:
            return None
        b = None
        for g in c['geom']:
            b = _union(b, g[1:])
        for r in c['refs']:
            cb = self.bbox(r['sname'], seen + (name,))
            if cb is None:
                continue
            for t in ref_transforms(r):
                b = _union(b, xform_box(cb, t))
        self._bb[name] = b
        return b

    def layer_bbox(self, name):
        out = {}
        for g in self.cells[name]['geom']:
            out[g[0]] = _union(out.get(g[0]), g[1:])
        return out

    def flatten_refs(self, top, want):
        """yield (sname, transform) of every placement of cells in `want`."""
        stack = [(top, (0.0, 0.0, 0.0, False, 1.0))]
        while stack:
            cell, T = stack.pop()
            for r in self.cells[cell]['refs']:
                for t in ref_transforms(r):
                    tt = compose(T, t)
                    if r['sname'] in want:
                        yield r['sname'], tt
                    elif r['sname'] in self.cells and self.cells[r['sname']]['refs']:
                        stack.append((r['sname'], tt))


def ref_transforms(r):
    refl = bool(r['strans'] & 0x8000)
    ang, mag = r['ang'], r['mag']
    xy = r['xy']
    if r['k'] == 'SREF':
        return [(float(xy[0]), float(xy[1]), ang, refl, mag)]
    cols, rows = r['cr']
    ox, oy = xy[0], xy[1]
    cx = ((xy[2] - ox) / cols, (xy[3] - oy) / cols)
    ry = ((xy[4] - ox) / rows, (xy[5] - oy) / rows)
    return [(ox + i * cx[0] + j * ry[0], oy + i * cx[1] + j * ry[1], ang, refl, mag)
            for i in range(cols) for j in range(rows)]


def apply(t, x, y):
    ox, oy, ang, refl, mag = t
    if refl:
        y = -y
    a = math.radians(ang)
    ca, sa = round(math.cos(a), 12), round(math.sin(a), 12)
    return ox + mag * (x * ca - y * sa), oy + mag * (x * sa + y * ca)


def compose(T, t):
    # point p -> T(t(p))
    ox, oy = apply(T, t[0], t[1])
    refl = T[3] != t[3]
    ang = (t[2] * (-1 if T[3] else 1) + T[2]) % 360
    return (ox, oy, ang, refl, T[4] * t[4])


def xform_box(b, t):
    pts = [apply(t, x, y) for x in (b[0], b[2]) for y in (b[1], b[3])]
    xs, ys = [p[0] for p in pts], [p[1] for p in pts]
    return (min(xs), min(ys), max(xs), max(ys))


def _union(a, b):
    if a is None:
        return tuple(b)
    return (min(a[0], b[0]), min(a[1], b[1]), max(a[2], b[2]), max(a[3], b[3]))


def inter(a, b):
    w = min(a[2], b[2]) - max(a[0], b[0])
    h = min(a[3], b[3]) - max(a[1], b[1])
    return (w, h) if w > 0 and h > 0 else None


def fp_boxes(path, w, h):
    """Innovus SCE.fp[.gz] 'Block: inst orient llx lly' -> placed boxes (um).
    Assumes the APR LEF box == GDS extent (true for sram_v3.vclef 287.51x241.93)."""
    import gzip
    op = gzip.open if path.endswith('.gz') else open
    out = []
    with op(path, 'rt') as f:
        for ln in f:
            if ln.startswith('Block:'):
                t = ln.split()
                ori, x, y = t[2], float(t[3]), float(t[4])
                ww, hh = (h, w) if ori in ('R90', 'R270', 'MX90', 'MY90') else (w, h)
                out.append((t[1], ori, (x, y, x + ww, y + hh)))
    return out


def fp_main(a):
    bl = fp_boxes(a.fp, a.w, a.h)
    pairs = [(bl[i][0], bl[j][0]) + inter(bl[i][2], bl[j][2])
             for i in range(len(bl)) for j in range(i + 1, len(bl))
             if inter(bl[i][2], bl[j][2])]
    area = sum(p[2] * p[3] for p in pairs)
    print('fp: %s\nn_inst: %d\nn_overlap_pairs: %d\noverlap_area_um2: %.3f'
          % (a.fp, len(bl), len(pairs), area))
    if a.v:
        for b in bl:
            print('  inst', b)
    print('NOOVERLAP: %s' % ('FAIL' if pairs else 'PASS'))
    return 1 if pairs else 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--fp', help='check an Innovus SCE.fp.gz instead of GDS')
    ap.add_argument('--w', type=float, default=287.51)
    ap.add_argument('--h', type=float, default=241.93)
    ap.add_argument('gds', nargs='?')
    ap.add_argument('--macro', default='sram_1024x8_t13')
    ap.add_argument('--sram-gds', help='reference macro GDS for true extent')
    ap.add_argument('--top')
    ap.add_argument('--std', action='store_true')
    ap.add_argument('--std-fail', action='store_true')
    ap.add_argument('--json', action='store_true')
    ap.add_argument('-v', action='store_true')
    a = ap.parse_args()
    if a.fp:
        return fp_main(a)
    if not a.gds:
        ap.error('need <gds> or --fp')

    lib = Lib(a.gds)
    u = lib.db_in_um
    top = a.top or (lib.top[0] if len(lib.top) == 1 else
                    max(lib.top, key=lambda n: len(lib.cells[n]['refs'])))
    mb_in = lib.bbox(a.macro) if a.macro in lib.cells else None
    src = 'in-design'
    mb = mb_in
    if a.sram_gds:
        ref = Lib(a.sram_gds)
        rb = ref.bbox(a.macro)
        rb = tuple(v * ref.db_in_um / u for v in rb)
        if mb is None or (rb[2] - rb[0]) * (rb[3] - rb[1]) > (mb[2] - mb[0]) * (mb[3] - mb[1]) + 1:
            src = 'ref-gds'
        mb = rb if mb is None else _union(mb, rb)
    if mb is None:
        print('ERROR: macro %s has no geometry; pass --sram-gds' % a.macro)
        return 2
    places = [t for _, t in lib.flatten_refs(top, {a.macro})]
    boxes = [xform_box(mb, t) for t in places]
    pairs = []
    for i in range(len(boxes)):
        for j in range(i + 1, len(boxes)):
            o = inter(boxes[i], boxes[j])
            if o:
                pairs.append((i, j, o[0] * u, o[1] * u))
    area = sum(p[2] * p[3] for p in pairs)
    res = {
        'gds': a.gds, 'top': top, 'macro': a.macro, 'extent_src': src,
        'macro_bbox_um': [round(v * u, 4) for v in mb],
        'n_inst': len(boxes), 'n_overlap_pairs': len(pairs),
        'overlap_area_um2': round(area, 3),
        'die_bbox_um': [round(v * u, 4) for v in lib.bbox(top)],
    }
    if a.v or a.json:
        res['instances'] = [{'origin': [round(t[0] * u, 3), round(t[1] * u, 3)],
                             'ang': t[2], 'refl': t[3],
                             'bbox': [round(v * u, 3) for v in b]}
                            for t, b in zip(places, boxes)]
        res['pairs'] = [[i, j, round(w, 3), round(h, 3)] for i, j, w, h in pairs]
    std_bad = 0
    if a.std:
        leaf = {}
        hits = []
        others = [(n, t) for n, t in lib.flatten_refs(top, set(lib.cells) - {a.macro})
                  if not lib.cells[n]['refs'] and 'VIA' not in n.upper()]
        for n, t in others:
            if n not in leaf:
                leaf[n] = lib.bbox(n)
            if leaf[n] is None:
                continue
            b = xform_box(leaf[n], t)
            for k, mbx in enumerate(boxes):
                o = inter(b, mbx)
                if o:
                    hits.append((n, k, round(o[0] * u, 3), round(o[1] * u, 3)))
        std_bad = len(hits)
        res['n_leaf_inst'] = len(others)
        res['n_leaf_into_macro'] = std_bad
        res['leaf_into_macro_sample'] = hits[:20]
    if a.json:
        print(json.dumps(res, indent=1))
    else:
        for k, v in res.items():
            if k not in ('instances', 'pairs', 'leaf_into_macro_sample'):
                print('%s: %s' % (k, v))
        if a.v:
            for d in res['instances']:
                print('  inst', d)
            for p in res['pairs']:
                print('  pair', p)
        if a.std and std_bad:
            for h in res['leaf_into_macro_sample']:
                print('  leaf-into-macro', h)
    fail = bool(pairs) or (a.std_fail and std_bad)
    print('NOOVERLAP: %s' % ('FAIL' if fail else 'PASS'))
    return 1 if fail else 0


if __name__ == '__main__':
    sys.exit(main())
