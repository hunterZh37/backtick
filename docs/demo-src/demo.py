#!/usr/bin/env python3
"""Backtick product demo: 15 s, 1280x720, 30 fps."""
import math, os, re, subprocess, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageChops

W, H, FPS = 1280, 720, 30
ACC = (217, 119, 87)
OUT = os.path.dirname(os.path.abspath(__file__))
FONTS = os.path.join(OUT, 'fonts')

# ---------------------------------------------------------------- fonts
IF = FONTS + '/'
_fc = {}
def inter(w, s):
    k = ('i', w, s)
    if k not in _fc: _fc[k] = ImageFont.truetype(IF + f'Inter-{w}.otf', s)
    return _fc[k]
def mono(s, b=False):
    k = ('m', b, s)
    if k not in _fc:
        _fc[k] = ImageFont.truetype(os.path.join(FONTS, 'DejaVuSansMono') + ('-Bold' if b else '') + '.ttf', s)
    return _fc[k]
def dsans(s):
    k = ('d', s)
    if k not in _fc: _fc[k] = ImageFont.truetype(os.path.join(FONTS, 'DejaVuSans.ttf'), s)
    return _fc[k]

# ---------------------------------------------------------------- math
def clamp(x, a=0.0, b=1.0): return max(a, min(b, x))
def prog(t, a, b): return clamp((t - a) / (b - a))
def eo(x): return 1 - (1 - x) ** 3
def eio(x): return 4 * x ** 3 if x < .5 else 1 - (-2 * x + 2) ** 3 / 2
def eback(x, s=1.7):
    x -= 1
    return 1 + (s + 1) * x ** 3 + s * x ** 2
def lerp(a, b, x): return a + (b - a) * x
def mix(a, b, x): return tuple(int(round(a[i] + (b[i] - a[i]) * x)) for i in range(3))

# ---------------------------------------------------------------- drawing helpers
def fade(im, a):
    if a >= 0.999: return im
    im = im.copy()
    im.putalpha(im.getchannel('A').point(lambda v, a=a: int(v * a)))
    return im

def comp(base, im, x, y, a=1.0):
    if a <= 0.003: return
    if a < 0.999: im = fade(im, a)
    x, y = int(round(x)), int(round(y))
    sx, sy = max(0, -x), max(0, -y)
    if sx or sy:
        if sx >= im.width or sy >= im.height: return
        im = im.crop((sx, sy, im.width, im.height)); x += sx; y += sy
    if x >= base.width or y >= base.height: return
    base.alpha_composite(im, (x, y))

_mc, _rc = {}, {}
def rmask(w, h, r):
    k = (w, h, r)
    if k not in _mc:
        S = 4
        m = Image.new('L', (w * S, h * S), 0)
        ImageDraw.Draw(m).rounded_rectangle([0, 0, w * S - 1, h * S - 1], int(r * S), fill=255)
        _mc[k] = m.resize((w, h), Image.LANCZOS)
    return _mc[k]
def rring(w, h, r, width=1):
    k = (w, h, r, width)
    if k not in _rc:
        S = 4
        m = Image.new('L', (w * S, h * S), 0)
        ImageDraw.Draw(m).rounded_rectangle([0, 0, w * S - 1, h * S - 1], int(r * S), outline=255, width=width * S)
        _rc[k] = m.resize((w, h), Image.LANCZOS)
    return _rc[k]

def _box(box):
    x0, y0, x1, y1 = [int(round(v)) for v in box]
    return x0, y0, x1 - x0, y1 - y0

def rrect(img, box, r, fill, a=1.0):
    x0, y0, w, h = _box(box)
    if w <= 0 or h <= 0: return
    if len(fill) == 4: a *= fill[3] / 255; fill = fill[:3]
    m = rmask(w, h, r)
    if a < 0.999: m = m.point(lambda v, a=a: int(v * a))
    lay = Image.new('RGBA', (w, h), fill + (255,)); lay.putalpha(m)
    comp(img, lay, x0, y0)

def rborder(img, box, r, col, a=1.0, width=1):
    x0, y0, w, h = _box(box)
    if w <= 0 or h <= 0 or a <= 0.003: return
    m = rring(w, h, r, width)
    if a < 0.999: m = m.point(lambda v, a=a: int(v * a))
    lay = Image.new('RGBA', (w, h), col + (255,)); lay.putalpha(m)
    comp(img, lay, x0, y0)

def text_a(img, xy, s, font, col, a=1.0, anchor='la'):
    if a <= 0.004: return
    d = ImageDraw.Draw(img)
    l, tp, r, b = d.textbbox(xy, s, font=font, anchor=anchor)
    l, tp, r, b = int(l) - 3, int(tp) - 3, int(r) + 3, int(b) + 3
    lay = Image.new('RGBA', (r - l, b - tp), col + (0,))
    ImageDraw.Draw(lay).text((xy[0] - l, xy[1] - tp), s, font=font, fill=col + (int(255 * a),), anchor=anchor)
    comp(img, lay, l, tp)

_dot = {}
def dot(d, col):
    k = (d, col)
    if k not in _dot:
        m = Image.new('L', (d * 4, d * 4), 0)
        ImageDraw.Draw(m).ellipse([0, 0, d * 4 - 1, d * 4 - 1], fill=255)
        m = m.resize((d, d), Image.LANCZOS)
        im = Image.new('RGBA', (d, d), col + (255,)); im.putalpha(m)
        _dot[k] = im
    return _dot[k]

def shadow(w, h, r, blur=28, op=170, off=18):
    pad = blur * 3
    m = Image.new('L', (w + 2 * pad, h + 2 * pad), 0)
    ImageDraw.Draw(m).rounded_rectangle([pad, pad + off, pad + w, pad + h + off], r, fill=op)
    m = m.filter(ImageFilter.GaussianBlur(blur))
    s = Image.new('RGBA', m.size, (0, 0, 0, 255)); s.putalpha(m)
    return s, pad

# ---------------------------------------------------------------- wallpaper
def make_wall(end=False):
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    v = yy / H
    top = np.array([12, 13, 18], np.float32); bot = np.array([19, 21, 28], np.float32)
    img = top[None, None] * (1 - v[..., None]) + bot[None, None] * v[..., None]
    def glow(cx, cy, r, col, s):
        d2 = ((xx - cx) ** 2 + (yy - cy) ** 2) / (r * r)
        return np.exp(-d2)[..., None] * np.array(col, np.float32)[None, None] * s
    if end:
        img *= 0.8
        img += glow(640, 330, 430, ACC, 0.13)
    else:
        img += glow(170, 700, 520, ACC, 0.16)
        img += glow(1160, 80, 560, (80, 100, 160), 0.16)
    img += np.random.default_rng(3).uniform(-1.2, 1.2, img.shape[:2])[..., None]
    return Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).convert('RGBA')
WALL = make_wall()
ENDBG = make_wall(end=True)

# ---------------------------------------------------------------- windows
WX, WY, WW, WH, TB = 150, 48, 980, 462, 34
SHADOW, SPAD = shadow(WW, WH, 12)

def window_base(title, bg, tb=(30, 32, 39)):
    im = Image.new('RGBA', (WW, WH), bg + (255,))
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, WW, TB - 1], fill=tb + (255,))
    d.line([0, TB - 1, WW, TB - 1], fill=(10, 11, 14, 255))
    for i, c in enumerate([(255, 95, 87), (254, 188, 46), (40, 200, 64)]):
        im.alpha_composite(dot(12, c), (14 + i * 20, 11))
    d.text((WW / 2, TB / 2), title, font=inter('SemiBold', 13), fill=(168, 172, 184), anchor='mm')
    return im

def finish_window(im):
    im = im.copy()
    im.putalpha(ImageChops.multiply(im.getchannel('A'), rmask(WW, WH, 12)))
    b = Image.new('RGBA', (WW, WH), (255, 255, 255, 255))
    b.putalpha(rring(WW, WH, 12).point(lambda v: int(v * 0.14)))
    im.alpha_composite(b)
    return im

def place_window(frame, win, a=1.0, scale=1.0, dy=0.0):
    sh = SHADOW
    nw, nh = WW, WH
    if abs(scale - 1) > 1e-3:
        nw, nh = int(WW * scale), int(WH * scale)
        win = win.resize((nw, nh), Image.BILINEAR)
        sh = SHADOW.resize((int(SHADOW.width * scale), int(SHADOW.height * scale)), Image.BILINEAR)
    x = WX + (WW - nw) / 2; y = WY + (WH - nh) / 2 + dy
    comp(frame, sh, x - SPAD * nw / WW, y - SPAD * nh / WH, a)
    comp(frame, win, x, y, a)

# ---------------------------------------------------------------- editor
CODE = [
    'import { Hotkey } from "./hotkey";',
    'import { Shots } from "./shots";',
    'const TICK = "`";',
    'const DOUBLE_TAP_MS = 280;',
    '',
    'export function onKey(key: string, at: number) {',
    '  if (key !== TICK) return;',
    '  const taps = Hotkey.count(key, at, DOUBLE_TAP_MS);',
    '  switch (taps) {',
    '    case 1: return Shots.capture();',
    '    case 2: return Shots.pasteBatch();',
    '    case 3: return Shots.openPanel();',
    '  }',
    '}',
    '',
    'export async function pasteBatch(app: App) {',
    '  const paths = await Shots.flush();',
    '  return app.isTerminal ? app.typePaths(paths) : app.pasteImages(paths);',
    '}',
]
KW = {'import', 'from', 'const', 'export', 'function', 'if', 'return', 'switch', 'case', 'async', 'await'}
def tok_color(tok, nxt):
    if tok.startswith('"'): return (152, 195, 121)
    if tok.isdigit(): return (209, 154, 102)
    if re.match(r'[A-Za-z_]\w*$', tok):
        if tok in KW: return (198, 120, 221)
        if tok in ('string', 'number'): return (86, 182, 194)
        if tok[0].isupper(): return (229, 192, 123)
        if nxt == '(': return (97, 175, 239)
        return (214, 218, 226)
    return (140, 146, 160)

CODE_X, CODE_Y, LH = 191 + 52, TB + 31 + 12, 20

def build_editor():
    im = window_base('capture.ts  —  backtick', (24, 26, 32))
    d = ImageDraw.Draw(im)
    d.rectangle([0, TB, 189, WH], fill=(19, 20, 25, 255))
    d.line([190, TB, 190, WH], fill=(10, 11, 14, 255))
    d.text((16, TB + 14), 'EXPLORER', font=inter('SemiBold', 10), fill=(110, 114, 126))
    rows = [('backtick', 0, 0), ('src', 1, 0), ('capture.ts', 2, 1), ('hotkey.ts', 2, 0), ('menubar.ts', 2, 0),
            ('panel.ts', 2, 0), ('paste.ts', 2, 0), ('shots.ts', 2, 0), ('package.json', 1, 0), ('README.md', 1, 0)]
    y = TB + 38
    for name, ind, act in rows:
        x = 14 + ind * 14
        if act: rrect(im, (6, y - 5, 184, y + 17), 5, (42, 45, 55))
        if '.' in name:
            col = (97, 175, 239) if name.endswith('.ts') else (229, 192, 123) if name.endswith('json') else (140, 146, 160)
            rrect(im, (x, y + 2, x + 8, y + 10), 2, col)
            d.text((x + 14, y - 1), name, font=inter('Regular', 12), fill=(236, 238, 242) if act else (160, 164, 176))
        else:
            d.text((x, y - 1), name, font=inter('SemiBold', 12), fill=(190, 194, 204))
        y += 24
    d.rectangle([191, TB, WW, TB + 30], fill=(19, 20, 25, 255))
    d.rectangle([191, TB, 191 + 120, TB + 30], fill=(24, 26, 32, 255))
    d.rectangle([191, TB, 191 + 120, TB + 1], fill=ACC + (255,))
    d.text((191 + 60, TB + 15), 'capture.ts', font=inter('Medium', 12), fill=(230, 232, 238), anchor='mm')
    d.text((191 + 180, TB + 15), 'paste.ts', font=inter('Medium', 12), fill=(120, 124, 136), anchor='mm')
    f = mono(14)
    for i, line in enumerate(CODE):
        y = CODE_Y + i * LH + 15
        d.text((191 + 36, y), str(i + 1), font=mono(12), fill=(78, 82, 94), anchor='rs')
        toks = re.findall(r'"[^"]*"|\d+|[A-Za-z_]\w*|\s+|.', line)
        x = CODE_X
        for j, tk in enumerate(toks):
            nxt = toks[j + 1] if j + 1 < len(toks) else ''
            if not tk.isspace(): d.text((x, y), tk, font=f, fill=tok_color(tk, nxt), anchor='ls')
            x += f.getlength(tk)
    return finish_window(im)
EDITOR = build_editor()

def ly(i): return WY + CODE_Y + i * LH
def lw(a, b): return max(mono(14).getlength(CODE[i]) for i in range(a, b + 1))
SELS = []
for (a, b, xin) in [(5, 13, -10), (8, 12, 6), (15, 18, -10)]:
    SELS.append((int(WX + CODE_X + xin), int(ly(a) - 4), int(WX + CODE_X + lw(a, b) + 14), int(ly(b) + LH + 2)))

_ed = WALL.copy(); place_window(_ed, EDITOR)
CROPS = [_ed.crop(s) for s in SELS]
ED_CROP2 = _ed.crop((WX, WY + TB, WX + 560, WY + TB + 300))

# ---------------------------------------------------------------- terminal
TERM_BASE = window_base('Ghostty', (15, 16, 20), tb=(24, 25, 30))
PATHS = [f'/tmp/backtick/shot-{k}.png' for k in (1, 2, 3)]
FULL = ' '.join(PATHS)
TYPE0, TYPE1, XF0 = 4.95, 5.75, 6.12

def draw_terminal(t):
    im = TERM_BASE.copy(); d = ImageDraw.Draw(im); f = mono(15)
    x0 = 22; y = TB + 28
    d.text((x0, y), '~/code/backtick', font=f, fill=(110, 170, 220), anchor='ls')
    x = x0 + f.getlength('~/code/backtick ')
    d.text((x, y), '%', font=f, fill=(140, 146, 160), anchor='ls'); x += f.getlength('% ')
    d.text((x, y), 'claude', font=f, fill=(236, 238, 242), anchor='ls')
    bx0, by0, bx1, by1 = x0, TB + 48, x0 + 440, TB + 126
    rborder(im, (bx0, by0, bx1, by1), 8, ACC, 0.9)
    d.text((bx0 + 18, by0 + 31), '✻', font=dsans(17), fill=ACC, anchor='ls')
    d.text((bx0 + 44, by0 + 31), 'Welcome to Claude Code!', font=mono(15, True), fill=(236, 238, 242), anchor='ls')
    d.text((bx0 + 44, by0 + 58), '/help for help · cwd: ~/code/backtick', font=mono(13), fill=(128, 132, 144), anchor='ls')
    ix0, iy0, ix1, iy1 = x0, TB + 146, WW - 22, TB + 194
    rborder(im, (ix0, iy0, ix1, iy1), 8, (120, 124, 136), 0.75)
    by = iy0 + 30
    d.text((ix0 + 16, by), '>', font=f, fill=(200, 204, 214), anchor='ls')
    tx = ix0 + 38
    if t < XF0:
        n = int(round(len(FULL) * prog(t, TYPE0, TYPE1)))
        s = FULL[:n]
        d.text((tx, by), s, font=f, fill=(236, 238, 242), anchor='ls')
        endx = tx + f.getlength(s)
    else:
        x = tx
        for k in range(3):
            tk = XF0 + 0.16 * k
            pa = 1 - prog(t, tk, tk + 0.12)
            ca = prog(t, tk + 0.10, tk + 0.28)
            wp = eio(prog(t, tk + 0.04, tk + 0.30))
            pw = f.getlength(PATHS[k]); chip = f'[Image #{k + 1}]'; cw = f.getlength(chip)
            w = lerp(pw, cw, wp)
            text_a(im, (x, by), PATHS[k], f, (236, 238, 242), pa, 'ls')
            if ca > 0:
                rrect(im, (x - 4, by - 16, x + cw + 4, by + 6), 5, ACC, 0.20 * ca)
                text_a(im, (x, by), chip, f, ACC, ca, 'ls')
            x += w + f.getlength(' ')
        endx = x
    typing = TYPE0 <= t <= TYPE1 + 0.05
    if typing or int(t * 2.4) % 2 == 0:
        d.rectangle([endx + 1, by - 15, endx + 9, by + 4], fill=(220, 222, 228, 255))
    d.text((ix0 + 4, iy1 + 24), '? for shortcuts', font=mono(12), fill=(98, 102, 114), anchor='ls')
    return finish_window(im)

# ---------------------------------------------------------------- thumbnails
_th = {}
def thumb(key, src, w, h, r=7):
    k = (key, w, h, r)
    if k not in _th:
        sw, sh = src.size; s = max(w / sw, h / sh)
        im = src.resize((max(w, int(sw * s + .5)), max(h, int(sh * s + .5))), Image.LANCZOS).crop((0, 0, w, h)).convert('RGBA')
        im.putalpha(rmask(w, h, r))
        b = Image.new('RGBA', (w, h), (255, 255, 255, 255)); b.putalpha(rring(w, h, r).point(lambda v: int(v * .2)))
        im.alpha_composite(b)
        _th[k] = im
    return _th[k]

def comp_scaled(base, im, cx, cy, s, a):
    if s <= 0.02 or a <= 0.003: return
    if abs(s - 1) > 1e-3:
        im = im.resize((max(2, int(im.width * s)), max(2, int(im.height * s))), Image.BILINEAR)
    comp(base, im, cx - im.width / 2, cy - im.height / 2, a)

# ---------------------------------------------------------------- chat
def build_chat_base():
    im = window_base('Chat', (22, 24, 30))
    d = ImageDraw.Draw(im)
    d.rectangle([0, TB, 229, WH], fill=(18, 19, 24, 255))
    d.line([230, TB, 230, WH], fill=(10, 11, 14, 255))
    rrect(im, (12, TB + 12, 218, TB + 40), 8, (32, 34, 42))
    d.text((26, TB + 26), 'Search', font=inter('Regular', 12), fill=(110, 114, 126), anchor='lm')
    convos = [('Maya Chen', "Can you send what's failing…", (94, 129, 172), True),
              ('Design crit', 'Mocks look great', (143, 170, 120), False),
              ('Dev team', 'Deploy is green', (160, 122, 163), False),
              ('Sam Ortiz', 'Lunch tomorrow?', (190, 150, 100), False)]
    y = TB + 54
    for name, prev, col, act in convos:
        if act: rrect(im, (8, y, 222, y + 50), 9, (38, 41, 50))
        im.alpha_composite(dot(34, col), (16, y + 8))
        d.text((33, y + 25), name[0], font=inter('SemiBold', 14), fill=(255, 255, 255), anchor='mm')
        d.text((60, y + 9), name, font=inter('SemiBold', 13), fill=(236, 238, 242))
        d.text((60, y + 28), prev, font=inter('Regular', 12), fill=(124, 128, 140))
        y += 56
    d.text((250, TB + 12), 'Maya Chen', font=inter('SemiBold', 15), fill=(240, 242, 246))
    d.text((250, TB + 33), 'Active now', font=inter('Regular', 11), fill=(120, 180, 130))
    d.line([231, TB + 54, WW, TB + 54], fill=(36, 38, 46, 255))
    return im
CHAT_BASE = build_chat_base()
MSGS = [('in', 'Hey! Quick question about the hotkey'),
        ('in', "Can you send what's failing in capture.ts?"),
        ('out', 'Sure, one sec')]
SEND0, PASTE_T = 10.15, 12.72
PICK = 1

def draw_chat(t):
    im = CHAT_BASE.copy(); d = ImageDraw.Draw(im)
    grow = eo(prog(t, 8.74, 8.95)) * (1 - eio(prog(t, SEND0 - 0.03, SEND0 + 0.23))) + eo(prog(t, PASTE_T - 0.06, PASTE_T + 0.14))
    ch = 44 + 74 * grow
    cx0, cx1 = 246, WW - 16
    cy1 = WH - 14; cy0 = cy1 - ch
    send = eio(prog(t, SEND0, SEND0 + 0.38))
    y = cy0 - 14
    items = list(MSGS) + ([('img', None)] if send > 0 else [])
    for kind, txt in reversed(items):
        if kind == 'img':
            tw, th = 128, 72; total = 3 * tw + 2 * 6
            yy = y - th + (1 - send) * 26; x = cx1 - total
            for i in range(3): comp(im, thumb(('c', i), CROPS[i], tw, th, 10), x + i * (tw + 6), yy, send)
            y -= (th + 10) * send
        else:
            f = inter('Regular', 14); w = f.getlength(txt) + 28; h = 34
            if kind == 'out': x1 = cx1; x0 = x1 - w; col = ACC; tc = (255, 255, 255)
            else: x0 = 246; x1 = x0 + w; col = (42, 45, 55); tc = (226, 229, 236)
            rrect(im, (x0, y - h, x1, y), 17, col)
            d.text((x0 + 14, y - h / 2), txt, font=f, fill=tc, anchor='lm')
            y -= h + 8
    rrect(im, (cx0, cy0, cx1, cy1), 14, (31, 33, 41))
    rborder(im, (cx0, cy0, cx1, cy1), 14, (255, 255, 255), 0.11)
    tw, th = 104, 60
    out_a = 1 - prog(t, SEND0 - 0.03, SEND0 + 0.1)
    slots = [(CROPS[i], 8.8 + 0.14 * i, out_a, i, ('c', i)) for i in range(3)] + [(None, PASTE_T, 1.0, 0, ('p', PICK))]
    for src, tp, fa, slot, key in slots:
        if t < tp or fa <= 0: continue
        img = thumb(('s',) + key, src if src is not None else PANEL_SRC[PICK], tw, th, 8)
        s = eback(prog(t, tp, tp + 0.3))
        a = fa * prog(t, tp, tp + 0.08)
        comp_scaled(im, img, cx0 + 10 + slot * (tw + 8) + tw / 2, cy0 + 10 + th / 2, s, a)
    d.text((cx0 + 16, cy1 - 22), 'Message', font=inter('Regular', 14), fill=(108, 112, 124), anchor='lm')
    bx, by = cx1 - 22, cy1 - 22
    im.alpha_composite(dot(28, ACC), (int(bx - 14), int(by - 14)))
    d.polygon([(bx, by - 7), (bx - 6, by - 1), (bx - 2, by - 1), (bx - 2, by + 7), (bx + 2, by + 7), (bx + 2, by - 1), (bx + 6, by - 1)], fill=(255, 255, 255, 255))
    return finish_window(im)

_t = WALL.copy(); place_window(_t, draw_terminal(7.5))
TERM_CROP = _t.crop((WX, WY + TB, WX + 560, WY + TB + 290))
_c = WALL.copy(); place_window(_c, draw_chat(7.9))
CHAT_CROP = _c.crop((WX + 231, WY + TB, WX + 760, WY + TB + 290))
PANEL_SRC = [CROPS[2], CROPS[1], CROPS[0], TERM_CROP, CHAT_CROP, ED_CROP2]

# ---------------------------------------------------------------- panel + cursor
PW, PH = 640, 312
PX, PY = WX + (WW - PW) // 2, WY + 62
TW, THh, GAP = 180, 100, 16
PADX = (PW - (3 * TW + 2 * GAP)) // 2
GY = 58
PSH, PSPAD = shadow(PW, PH, 16, blur=22, op=180, off=14)
P_IN, P_HOV, P_CLICK, P_OUT = 11.5, 12.3, 12.5, 12.6

def thumb_pos(i):
    r, c = divmod(i, 3)
    return PADX + c * (TW + GAP), GY + r * (THh + GAP)

def draw_panel(frame, t):
    a = eo(prog(t, P_IN, P_IN + 0.22)) * (1 - eio(prog(t, P_OUT, P_OUT + 0.22)))
    if a <= 0.003: return
    sc = lerp(0.95, 1.0, eo(prog(t, P_IN, P_IN + 0.28))) * lerp(1, 0.97, eio(prog(t, P_OUT, P_OUT + 0.22)))
    p = frame.crop((PX, PY, PX + PW, PY + PH)).filter(ImageFilter.GaussianBlur(22))
    p.alpha_composite(Image.new('RGBA', (PW, PH), (26, 28, 36, 150)))
    d = ImageDraw.Draw(p)
    p.alpha_composite(keycap(0, 1, 24), (14, 18))
    d.text((46, 30), 'Recent shots', font=inter('SemiBold', 14), fill=(236, 238, 244), anchor='lm')
    d.text((PW - 24, 30), 'Click to paste  ·  esc to close', font=inter('Regular', 12), fill=(150, 154, 166), anchor='rm')
    hov = eo(prog(t, P_HOV, P_HOV + 0.12))
    ck = clamp(1 - abs(t - (P_CLICK + 0.04)) / 0.06) if t >= P_CLICK else 0
    for i, src in enumerate(PANEL_SRC):
        x, y = thumb_pos(i)
        th = thumb(('p', i), src, TW, THh, 8)
        s = 1.0 + (0.04 * hov - 0.06 * ck if i == PICK else 0)
        if i == PICK and hov > 0:
            rrect(p, (x - 4, y - 4, x + TW + 4, y + THh + 4), 11, ACC, 0.25 * hov)
        comp_scaled(p, th, x + TW / 2, y + THh / 2, s, 1.0)
        if i == PICK and hov > 0:
            rborder(p, (x + TW / 2 - TW * s / 2 - 3, y + THh / 2 - THh * s / 2 - 3, x + TW / 2 + TW * s / 2 + 3, y + THh / 2 + THh * s / 2 + 3), 10, ACC, hov, 2)
        lab = ['now', '4s', '9s', '2m', '5m', '12m'][i]
        lf = inter('Medium', 10); lwid = lf.getlength(lab) + 12
        rrect(p, (x + 6, y + THh - 22, x + 6 + lwid, y + THh - 6), 8, (0, 0, 0, 150))
        d.text((x + 12, y + THh - 14), lab, font=lf, fill=(230, 232, 238), anchor='lm')
    p.putalpha(ImageChops.multiply(p.getchannel('A'), rmask(PW, PH, 16)))
    b = Image.new('RGBA', (PW, PH), (255, 255, 255, 255)); b.putalpha(rring(PW, PH, 16).point(lambda v: int(v * .18)))
    p.alpha_composite(b)
    sh = PSH
    if abs(sc - 1) > 1e-3:
        p = p.resize((int(PW * sc), int(PH * sc)), Image.BILINEAR)
        sh = PSH.resize((int(PSH.width * sc), int(PSH.height * sc)), Image.BILINEAR)
    cx, cy = PX + PW / 2, PY + PH / 2
    comp(frame, sh, cx - sh.width / 2, cy - sh.height / 2, a)
    comp(frame, p, cx - p.width / 2, cy - p.height / 2, a)

def make_arrow():
    S = 4
    pts = [(0, 0), (0, 17), (4.2, 13.2), (7, 19.6), (9.8, 18.4), (7.1, 12.2), (12.4, 12.2)]
    im = Image.new('RGBA', (20 * S, 26 * S), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    P = [((x + 2) * S, (y + 2) * S) for x, y in pts]
    d.polygon(P, fill=(255, 255, 255, 255), outline=(0, 0, 0, 255), width=int(1.3 * S))
    return im.resize((20, 26), Image.LANCZOS)
ARROW = make_arrow()

def draw_cursor(frame, t):
    if not (11.8 <= t <= 13.2): return
    x0, y0 = PX + PW + 150, PY + PH + 100
    tx, ty = thumb_pos(PICK)
    x1, y1 = PX + tx + TW / 2 + 14, PY + ty + THh / 2 + 10
    m = eio(prog(t, 11.86, 12.3))
    x, y = lerp(x0, x1, m), lerp(y0, y1, m)
    a = prog(t, 11.8, 11.9) * (1 - prog(t, 13.0, 13.15))
    if t >= P_CLICK:
        rp = prog(t, P_CLICK, P_CLICK + 0.35)
        if rp < 1:
            r = 6 + 22 * eo(rp)
            rborder(frame, (x - r, y - r, x + r, y + r), int(r), ACC, (1 - rp) * 0.9, 2)
    comp(frame, ARROW, x - 2, y - 2, a)

# ---------------------------------------------------------------- menu bar
EF = ImageFont.truetype(os.path.join(FONTS, 'NotoColorEmoji.ttf'), 109)
_e = Image.new('RGBA', (160, 160), (0, 0, 0, 0))
ImageDraw.Draw(_e).text((10, 10), '\U0001F4F7', font=EF, embedded_color=True)
_e = _e.crop(_e.getbbox())
EMO = _e.resize((int(_e.width * 16 / _e.height), 16), Image.LANCZOS)
INC = [1.45, 2.63, 3.57]
RESET = 6.3
CLOCK = 'Thu Dec 3    9:41 PM'
CR = W - 16 - inter('Medium', 13).getlength(CLOCK) - 24
ICON_C = (CR - 22, 13)

def draw_menubar(frame, t, app):
    comp(frame, Image.new('RGBA', (W, 26), (12, 13, 17, 205)), 0, 0)
    d = ImageDraw.Draw(frame)
    fb = inter('Bold', 13); fr = inter('Regular', 13)
    d.text((20, 13), app, font=fb, fill=(240, 242, 246), anchor='lm')
    x = 20 + fb.getlength(app) + 22
    for m in ['File', 'Edit', 'View', 'Window', 'Help']:
        d.text((x, 13), m, font=fr, fill=(205, 208, 216), anchor='lm'); x += fr.getlength(m) + 20
    d.text((W - 16, 13), CLOCK, font=inter('Medium', 13), fill=(236, 238, 242), anchor='rm')
    n = sum(1 for ti in INC if t >= ti)
    cv = (1.0 if n > 0 else 0.0) * (1 - prog(t, RESET, RESET + 0.2))
    last = max([ti for ti in INC if t >= ti], default=None)
    pulse = (1 - prog(t, last, last + 0.7)) if last is not None else 0
    sc = 1 + 0.4 * (1 - eo(prog(t, last, last + 0.3))) if last is not None else 1
    fc = inter('Bold', 13)
    cw = fc.getlength(str(max(n, 1)))
    width = EMO.width + (5 + cw) * cv
    x0 = CR - width
    if cv > 0 or pulse > 0:
        rrect(frame, (x0 - 7, 3, CR + 7, 23), 6, (255, 255, 255), 0.09 * cv)
        rrect(frame, (x0 - 7, 3, CR + 7, 23), 6, ACC, 0.75 * pulse * cv)
    comp(frame, EMO, x0, 5)
    if cv > 0:
        f2 = inter('Bold', max(8, int(round(13 * sc))))
        text_a(frame, (x0 + EMO.width + 5 + cw / 2, 13), str(n), f2, (255, 255, 255), cv, 'mm')

# ---------------------------------------------------------------- capture overlay
CAPS = [dict(press=0.35, d0=0.62, d1=1.32, rel=1.40, sel=SELS[0], crop=CROPS[0]),
        dict(press=2.00, d0=2.12, d1=2.50, rel=2.58, sel=SELS[1], crop=CROPS[1]),
        dict(press=2.95, d0=3.07, d1=3.45, rel=3.52, sel=SELS[2], crop=CROPS[2])]

def crosshair(frame, x, y, a):
    lay = Image.new('RGBA', (60, 60), (0, 0, 0, 0)); d = ImageDraw.Draw(lay)
    c = 30
    for col, w in [((0, 0, 0, 200), 3), ((255, 255, 255, 255), 1)]:
        d.line([c - 12, c, c + 12, c], fill=col, width=w)
        d.line([c, c - 12, c, c + 12], fill=col, width=w)
    comp(frame, lay, x - c, y - c, a)

def draw_capture(frame, t):
    for c in CAPS:
        if t < c['press'] or t > c['rel'] + 0.6: continue
        x0, y0, x1, y1 = c['sel']
        dim = eo(prog(t, c['press'], c['press'] + 0.12)) * (1 - prog(t, c['rel'] + 0.05, c['rel'] + 0.25))
        dp = eio(prog(t, c['d0'], c['d1']))
        cx, cy = lerp(x0, x1, dp), lerp(y0, y1, dp)
        if dim > 0:
            ov = Image.new('RGBA', (W, H), (0, 0, 0, int(255 * 0.46 * dim)))
            if t >= c['d0'] and cx > x0 + 1:
                ImageDraw.Draw(ov).rectangle([x0, y0, cx, cy], fill=(0, 0, 0, 0))
            comp(frame, ov, 0, 0)
        if c['d0'] <= t < c['rel'] + 0.05 and cx > x0 + 1:
            ImageDraw.Draw(frame).rectangle([x0, y0, cx, cy], outline=(255, 255, 255, 230), width=1)
        if c['press'] + 0.08 <= t < c['rel']:
            ca = prog(t, c['press'] + 0.08, c['press'] + 0.16)
            crosshair(frame, cx, cy, ca)
            if t >= c['d0']:
                lab = f'{int(cx - x0)} × {int(cy - y0)}'
                f = mono(11); lwid = f.getlength(lab) + 12
                rrect(frame, (cx + 12, cy + 12, cx + 12 + lwid, cy + 30), 5, (0, 0, 0, 190))
                ImageDraw.Draw(frame).text((cx + 18, cy + 21), lab, font=f, fill=(240, 240, 240), anchor='lm')
        if c['rel'] <= t < c['rel'] + 0.3:
            fa = 0.8 * (1 - eo(prog(t, c['rel'], c['rel'] + 0.3)))
            comp(frame, Image.new('RGBA', (x1 - x0, y1 - y0), (255, 255, 255, 255)), x0, y0, fa)
        if c['rel'] + 0.06 <= t < c['rel'] + 0.5:
            p = eio(prog(t, c['rel'] + 0.06, c['rel'] + 0.5))
            sx, sy = (x0 + x1) / 2, (y0 + y1) / 2
            s = lerp(1, 0.05, eo(prog(t, c['rel'] + 0.06, c['rel'] + 0.5)))
            im = c['crop'].convert('RGBA')
            comp_scaled(frame, im, lerp(sx, ICON_C[0], p), lerp(sy, ICON_C[1], p), s, 1 - 0.5 * p)

# ---------------------------------------------------------------- confirmation card (beat 1)
CARD_W, CARD_H = 360, 64
CARD_X, CARD_Y = (W - CARD_W) // 2, H - 48 - CARD_H
CSH, CSPAD = shadow(CARD_W, CARD_H, 12, blur=14, op=150, off=6)
CARD_OUT = 3.75   # fade 3.75 to 4.00, gone before the switch to Ghostty

def make_check(sz=16):
    S = 4; im = Image.new('RGBA', (sz * S, sz * S), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    d.ellipse([0, 0, sz * S - 1, sz * S - 1], fill=(52, 199, 89, 255))
    d.line([(4.3 * S, 8.3 * S), (7.0 * S, 11.0 * S), (11.8 * S, 5.4 * S)], fill=(255, 255, 255, 255), width=int(1.9 * S), joint='curve')
    return im.resize((sz, sz), Image.LANCZOS)
CHECK = make_check()

def draw_card(frame, t):
    if t < INC[0] or t > CARD_OUT + 0.25: return
    a = eo(prog(t, INC[0], INC[0] + 0.2)) * (1 - prog(t, CARD_OUT, CARD_OUT + 0.25))
    if a <= 0.003: return
    y = int(round(CARD_Y + 8 * (1 - eo(prog(t, INC[0], INC[0] + 0.25)))))
    x = CARD_X
    p = frame.crop((x, y, x + CARD_W, y + CARD_H)).filter(ImageFilter.GaussianBlur(18))
    p.alpha_composite(Image.new('RGBA', (CARD_W, CARD_H), (26, 26, 30, 178)))
    n = sum(1 for ti in INC if t >= ti)
    k = n - 1
    if k > 0: p.alpha_composite(thumb(('card', k - 1), CROPS[k - 1], 64, 44, 4), (10, 10))
    comp(p, thumb(('card', k), CROPS[k], 64, 44, 4), 10, 10, prog(t, INC[k], INC[k] + 0.12) if k > 0 else 1.0)
    d = ImageDraw.Draw(p)
    tx = 86
    p.alpha_composite(CHECK, (tx, 13))
    d.text((tx + 22, 21), 'Screenshot successfully captured', font=inter('Bold', 13), fill=(242, 243, 246), anchor='lm')
    f2 = inter('Regular', 11); fm = mono(12, True); g = (150, 154, 166)
    bx = tx; by = 46
    for seg, fnt, col in [(f'{n} in queue \u00b7 press ', f2, g), ('``', fm, (196, 200, 210)), (' to paste', f2, g)]:
        d.text((bx, by), seg, font=fnt, fill=col, anchor='ls'); bx += fnt.getlength(seg)
    p.putalpha(ImageChops.multiply(p.getchannel('A'), rmask(CARD_W, CARD_H, 12)))
    b = Image.new('RGBA', (CARD_W, CARD_H), (255, 255, 255, 255)); b.putalpha(rring(CARD_W, CARD_H, 12).point(lambda v: int(v * .16)))
    p.alpha_composite(b)
    comp(frame, CSH, x - CSPAD, y - CSPAD, a)
    comp(frame, p, x, y, a)

# ---------------------------------------------------------------- key caps HUD
_ic = {}
def ink_center(font, ch):
    k = (id(font), ch)
    if k not in _ic:
        sz = int(font.size * 2)
        m = Image.new('L', (sz, sz), 0)
        ImageDraw.Draw(m).text((sz // 4, sz // 4), ch, font=font, fill=255)
        b = m.getbbox()
        _ic[k] = ((b[0] + b[2]) / 2 - sz // 4, (b[1] + b[3]) / 2 - sz // 4)
    return _ic[k]

_kc = {}
def keycap(press, lit, size=72):
    press = round(press * 10) / 10; lit = round(lit * 10) / 10
    k = (press, lit, size)
    if k in _kc: return _kc[k]
    S = 3; s = size * S; u = size / 72 * S
    im = Image.new('RGBA', (s, s), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    top = press * 4 * u
    d.rounded_rectangle([0, top, s - 1, s - 1], radius=int(15 * u), fill=(17, 18, 23, 255),
                        outline=(84, 88, 102, 255), width=max(1, int(1.3 * u)))
    lip = (9 - 6 * press) * u
    face = mix((50, 53, 63), (70, 54, 49), lit * 0.7)
    fx0, fy0, fx1, fy1 = 4 * u, top + 3 * u, s - 1 - 4 * u, s - 1 - lip
    d.rounded_rectangle([fx0, fy0, fx1, fy1], radius=int(12 * u), fill=face + (255,))
    d.line([fx0 + 12 * u, fy0 + 1.5 * u, fx1 - 12 * u, fy0 + 1.5 * u], fill=(255, 255, 255, 46), width=max(1, int(u)))
    f = mono(int(96 * size / 72 * S), True)
    gc = mix((242, 244, 248), ACC, lit)
    cx, cy = (fx0 + fx1) / 2, (fy0 + fy1) / 2
    gx, gy = ink_center(f, '`')
    d.text((cx - gx, cy - gy + 4 * u), '`', font=f, fill=gc + (255,))
    im = im.resize((size, size), Image.LANCZOS)
    _kc[k] = im
    return im

_gl = {}
def glow_img(size):
    if size not in _gl:
        pad = 30
        m = Image.new('L', (size + 2 * pad, size + 2 * pad), 0)
        ImageDraw.Draw(m).rounded_rectangle([pad, pad, pad + size, pad + size], 16, fill=255)
        m = m.filter(ImageFilter.GaussianBlur(14))
        g = Image.new('RGBA', m.size, ACC + (255,)); g.putalpha(m)
        _gl[size] = g
    return _gl[size]

def pamt(t, p):
    dt = t - p
    if dt < 0: return 0.0
    if dt < 0.05: return dt / 0.05
    if dt < 0.11: return 1.0
    if dt < 0.24: return 1 - (dt - 0.11) / 0.13
    return 0.0
def litf(t, p):
    if t < p: return 0.0
    return 1 - 0.55 * prog(t, p + 0.25, p + 0.9)

def draw_key(frame, cx, cy, K, press, lit, sc, a):
    g = glow_img(K)
    comp_scaled(frame, g, cx, cy + 3, sc, (0.55 * press + 0.28 * lit) * a)
    comp_scaled(frame, keycap(press, lit, K), cx, cy, sc, a)

BEATS = [dict(n=1, presses=[0.35, 2.00, 2.95], a0=0.20, a1=3.88, cap='` to capture. Do it as many times as you like.'),
         dict(n=2, presses=[4.60, 4.76], a0=4.42, a1=7.88, cap='` ` pastes the whole batch. Paths in terminals.'),
         dict(n=2, presses=[8.50, 8.66], a0=8.35, a1=10.88, cap='Images in every other app.'),
         dict(n=3, presses=[11.15, 11.30, 11.45], a0=11.00, a1=13.42, cap='` ` ` opens your shots. Click to paste.')]

def rich(frame, text, cx, base, size, a, col=(236, 238, 244)):
    fi = inter('Medium', size); fm = mono(int(size * 1.45), True)
    runs = []
    for ch in text:
        isb = ch == '`'
        if runs and runs[-1][1] == isb and not isb: runs[-1][0] += ch
        else: runs.append([ch, isb])
    K = int(size * 1.25)
    ws = [(K + 6) if b else fi.getlength(s) for s, b in runs]
    x = cx - sum(ws) / 2
    for (s, b), w in zip(runs, ws):
        if b: comp(frame, keycap(0, 1, K), x + 3, base - size * 0.36 - K / 2, a)
        else: text_a(frame, (x, base), s, fi, col, a, 'ls')
        x += w

def draw_hud(frame, t):
    for bi, b in enumerate(BEATS):
        if not (b['a0'] <= t <= b['a1']): continue
        lift = eo(prog(t, 1.40, 1.65)) if bi == 0 else 0.0
        A = eo(prog(t, b['a0'], b['a0'] + 0.2)) * (1 - prog(t, b['a1'] - 0.22, b['a1']))
        n = b['n']; K = 72; G = 14; P = 14
        w = n * K + (n - 1) * G + 2 * P; h = K + 2 * P + 2
        cx, cy = 640, 584 - 66 * lift
        x0, y0 = cx - w / 2, cy - h / 2
        rrect(frame, (x0, y0, x0 + w, y0 + h), 22, (10, 11, 15), 0.78 * A)
        rborder(frame, (x0, y0, x0 + w, y0 + h), 22, (255, 255, 255), 0.11 * A)
        for i in range(n):
            ps = b['presses'] if n == 1 else [b['presses'][i]]
            first = ps[0]
            ap = prog(t, first - 0.12, first + 0.02)
            if ap <= 0: continue
            sc = eback(prog(t, first - 0.12, first + 0.12))
            press = max(pamt(t, p) for p in ps); lit = max(litf(t, p) for p in ps)
            kx = x0 + P + i * (K + G) + K / 2; ky = y0 + P + K / 2
            draw_key(frame, kx, ky, K, press, lit, sc, A * ap)
        ca = eo(prog(t, b['a0'] + 0.1, b['a0'] + 0.35)) * (1 - prog(t, b['a1'] - 0.2, b['a1']))
        rich(frame, b['cap'], 640, 682 - 85 * lift + 8 * (1 - eo(prog(t, b['a0'] + 0.1, b['a0'] + 0.4))), 25, ca)

# ---------------------------------------------------------------- end card
END0 = 13.45
def draw_end(frame, t):
    a = eio(prog(t, END0, END0 + 0.35))
    if a <= 0: return
    comp(frame, ENDBG, 0, 0, a)
    kp = prog(t, END0 + 0.2, END0 + 0.48)
    if kp > 0:
        lit = 1.0
        press = pamt(t, END0 + 0.62)
        draw_key(frame, 640, 280, 96, press, lit, eback(kp), min(1, kp * 3))
    e = eo(prog(t, END0 + 0.35, END0 + 0.7))
    text_a(frame, (640, 392 + 12 * (1 - e)), 'Backtick', inter('Bold', 76), (244, 245, 248), e, 'mm')
    e2 = eo(prog(t, END0 + 0.55, END0 + 0.9))
    rich(frame, 'Screenshot with `. Paste with ` `.', 640, 470 + 10 * (1 - e2), 28, e2, (200, 204, 214))

# ---------------------------------------------------------------- frame
def frame(t):
    f = WALL.copy()
    def tr(T): return eo(prog(t, T, T + 0.35))
    if t < 4.35:
        place_window(f, EDITOR)
    if 4.0 <= t < 8.35:
        e = tr(4.0); place_window(f, draw_terminal(t), e, lerp(0.965, 1, e), 16 * (1 - e))
    if t >= 8.0:
        e = tr(8.0); place_window(f, draw_chat(t), e, lerp(0.965, 1, e), 16 * (1 - e))
    draw_panel(f, t)
    draw_cursor(f, t)
    app = 'Editor' if t < 4.15 else 'Ghostty' if t < 8.15 else 'Chat'
    draw_menubar(f, t, app)
    draw_capture(f, t)
    draw_card(f, t)
    draw_hud(f, t)
    draw_end(f, t)
    return f.convert('RGB')

SCENES = [('s1', 0, 120), ('s2', 120, 240), ('s3', 240, 330), ('s4', 330, 450)]

def render(sc):
    name, i0, i1 = sc
    tmp = os.path.join(OUT, f'{name}.part.mp4')
    p = subprocess.Popen(['ffmpeg', '-y', '-loglevel', 'error', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-s', f'{W}x{H}',
                          '-r', str(FPS), '-i', '-', '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '18',
                          '-partitions', 'i8x8,i4x4', '-x264-params', 'stitchable=1',
                          '-pix_fmt', 'yuv420p', '-r', str(FPS), tmp], stdin=subprocess.PIPE)
    for i in range(i0, i1):
        p.stdin.write(frame(i / FPS).tobytes())
    p.stdin.close()
    if p.wait() != 0: raise SystemExit(f'ffmpeg failed on {name}')
    os.replace(tmp, os.path.join(OUT, f'{name}.mp4'))
    return name

if __name__ == '__main__':
    if sys.argv[1] == 'stills':
        ts = [float(x) for x in sys.argv[2:]]
        for t in ts:
            frame(t).save(os.path.join(OUT, f'still_{t:05.2f}.png'))
    elif sys.argv[1] == 'render':
        from multiprocessing import Pool
        only = sys.argv[2:]
        todo = [sc for sc in SCENES if not only or sc[0] in only]
        with Pool(2) as pool:
            print(pool.map(render, todo))
