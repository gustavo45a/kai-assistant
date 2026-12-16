#!/usr/bin/env python3
"""Genera la mascota "zorrito" (28 cuadros): PNG 480x480, GIF a 2 s y a 0.45 s por cuadro, y los cuadros
de 320x320 que usa el widget de Android.

Estilo vector plano, sin degradados ni contornos. Se dibuja a 4x y se reduce para suavizar los bordes.

Uso:  python3 generar_zorrito.py <carpeta_salida>
Requiere Pillow.
"""
import math
import os
import sys
from PIL import Image, ImageChops, ImageDraw

S = 4                      # sobremuestreo
W = 480

# Paleta
BG = "#5B2A86"
GROUND = "#7C4DAA"
ORANGE = "#FF9F5A"
CREAM = "#FFF1DD"
DARK = "#3A1A5E"
PINK = "#FF8FA3"
CLOUD = "#7440A3"
YELLOW = "#FFD93D"
RED = "#E5383B"
GREEN = "#6BCB77"
BROWN = "#7A4A2A"
TEAR = "#8FD3FF"

GROUND_Y = 392


def new():
    return Image.new("RGBA", (W * S, W * S), (0, 0, 0, 0))


def ell(d, cx, cy, rx, ry, fill):
    d.ellipse([(cx - rx) * S, (cy - ry) * S, (cx + rx) * S, (cy + ry) * S], fill=fill)


def poly(d, pts, fill):
    d.polygon([(x * S, y * S) for x, y in pts], fill=fill)


def line(d, pts, fill, width):
    """Línea gruesa con extremos redondos."""
    p = [(x * S, y * S) for x, y in pts]
    d.line(p, fill=fill, width=int(width * S), joint="curve")
    r = width * S / 2
    for x, y in (p[0], p[-1]):
        d.ellipse([x - r, y - r, x + r, y + r], fill=fill)


def rot(layer, angle, cx, cy):
    return layer.rotate(angle, center=(cx * S, cy * S), resample=Image.BICUBIC)


def rot_pt(x, y, angle, cx, cy):
    """Gira un punto (en pantalla, y hacia abajo) `angle` grados en sentido antihorario."""
    a = math.radians(angle)
    dx, dy = x - cx, y - cy
    return cx + dx * math.cos(a) + dy * math.sin(a), cy - dx * math.sin(a) + dy * math.cos(a)


def clip_circle(layer, cx, cy, r):
    mask = Image.new("L", layer.size, 0)
    ImageDraw.Draw(mask).ellipse([(cx - r) * S, (cy - r) * S, (cx + r) * S, (cy + r) * S], fill=255)
    layer.putalpha(ImageChops.multiply(layer.getchannel("A"), mask))
    return layer


def clip_poly(layer, pts):
    mask = Image.new("L", layer.size, 0)
    ImageDraw.Draw(mask).polygon([(x * S, y * S) for x, y in pts], fill=255)
    layer.putalpha(ImageChops.multiply(layer.getchannel("A"), mask))
    return layer


def heart(d, cx, cy, s, fill):
    r = s * 0.28
    ell(d, cx - r, cy - r * 0.4, r * 1.1, r * 1.1, fill)
    ell(d, cx + r, cy - r * 0.4, r * 1.1, r * 1.1, fill)
    poly(d, [(cx - s * 0.52, cy - r * 0.1), (cx + s * 0.52, cy - r * 0.1), (cx, cy + s * 0.62)], fill)


def star4(d, cx, cy, r, fill):
    k = r * 0.28
    poly(d, [(cx, cy - r), (cx + k, cy - k), (cx + r, cy), (cx + k, cy + k), (cx, cy + r), (cx - k, cy + k), (cx - r, cy), (cx - k, cy - k)], fill)


# ---------------------------------------------------------------- escena
def scene(night, cloud_x=None, twinkle=0):
    img = Image.new("RGBA", (W * S, W * S), BG)
    d = ImageDraw.Draw(img)
    d.rectangle([0, GROUND_Y * S, W * S, W * S], fill=GROUND)
    if night:
        # luna creciente
        ell(d, 392, 92, 34, 34, CREAM)
        ell(d, 408, 82, 30, 30, BG)
        stars = [(70, 80, 9), (150, 150, 6), (225, 70, 7), (320, 160, 6), (430, 190, 8), (110, 240, 5)]
        for i, (x, y, r) in enumerate(stars):
            rr = r + (2 if (i + twinkle) % 2 == 0 else -1)
            star4(d, x, y, rr, CREAM)
    elif cloud_x is not None:
        x, y = cloud_x, 100
        y = 62
        d.rounded_rectangle([(x - 56) * S, (y - 4) * S, (x + 56) * S, (y + 22) * S], radius=13 * S, fill=CLOUD)
        ell(d, x - 24, y - 6, 22, 20, CLOUD)
        ell(d, x + 12, y - 14, 28, 26, CLOUD)
    return img


# ---------------------------------------------------------------- zorrito de pie
def fox_stand(img, p):
    cx = 240 + p.get("dx", 0)
    dy = p.get("dy", 0)
    bob = p.get("bob", 0) + dy
    look = p.get("look", 0)
    side = -1 if look >= 0 else 1      # la cola va al lado contrario al que mira
    if look == 0:
        side = p.get("tail_side", 1)
    hx = cx
    hy = 232 + bob

    # cola
    t = new()
    td = ImageDraw.Draw(t)
    tcx, tcy, trx, ry = cx + side * 116, 318 + dy, 46, 94
    ang = -side * 22 + p.get("tail", 0)
    if p.get("tail_up"):
        tcx, tcy, trx, ry = cx + side * 92, 280 + dy, 46, 102
        ang = -side * 10
    ell(td, tcx, tcy, trx, ry, ORANGE)
    tip = new()
    ell(ImageDraw.Draw(tip), tcx, tcy, trx, ry, CREAM)
    tipx, tipy = rot_pt(tcx, tcy - ry * 0.82, ang, tcx, tcy)
    tip = clip_circle(rot(tip, ang, tcx, tcy), tipx, tipy, 60)
    t = rot(t, ang, tcx, tcy)
    img.alpha_composite(t)
    img.alpha_composite(tip)

    # orejas
    ear_up = p.get("ear_up", 0)
    for sgn, key in ((-1, "ear_l"), (1, "ear_r")):
        e = new()
        ed = ImageDraw.Draw(e)
        bx = hx + sgn * 70
        by = hy - 62
        tipx_, tipy_ = hx + sgn * 92, hy - 160 - ear_up
        base = [(hx + sgn * 104, by + 6), (hx + sgn * 40, by - 14), (tipx_, tipy_)]
        poly(ed, base, ORANGE)
        dark = new()
        poly(ImageDraw.Draw(dark), base, DARK)
        dark = clip_poly(dark, [(hx + sgn * 160, tipy_ - 10), (hx + sgn * 10, tipy_ - 10), (hx + sgn * 10, tipy_ + 36), (hx + sgn * 160, tipy_ + 36)])
        e.alpha_composite(dark)
        poly(ed, [(hx + sgn * 92, by - 4), (hx + sgn * 58, by - 16), (tipx_ - sgn * 4, tipy_ + 52)], PINK)
        ang = p.get(key, 0)
        if ang:
            e = rot(e, sgn * -ang, bx, by)
        img.alpha_composite(e)

    # cuerpo y patitas
    b = new()
    bd = ImageDraw.Draw(b)
    squash = p.get("squash", 0)
    ell(bd, cx, 345 + bob * 0.5 + dy * 0.5 + squash, 80 + squash, 72 - squash, ORANGE)
    img.alpha_composite(b)
    f = new()
    fd = ImageDraw.Draw(f)
    ll, lr = p.get("foot_l", 0), p.get("foot_r", 0)
    ell(fd, cx - 38, 418 - ll + dy, 31, 17, CREAM)
    ell(fd, cx + 38, 418 - lr + dy, 31, 17, CREAM)
    img.alpha_composite(f)

    # cabeza
    h = new()
    hd = ImageDraw.Draw(h)
    ell(hd, hx, hy, 108, 86, ORANGE)
    # mechones de las mejillas
    for sgn in (-1, 1):
        o = look * 5
        poly(hd, [(hx + sgn * 84 + o, hy + 4), (hx + sgn * 124 + o, hy + 18), (hx + sgn * 100 + o, hy + 25),
                  (hx + sgn * 128 + o, hy + 42), (hx + sgn * 98 + o, hy + 44), (hx + sgn * 118 + o, hy + 62),
                  (hx + sgn * 78 + o, hy + 50)], CREAM)
    img.alpha_composite(h)

    m = new()
    md = ImageDraw.Draw(m)
    fx = hx + look * 11                     # las facciones se desplazan hacia donde mira
    ell(md, fx, hy + 30, 50, 33, CREAM)       # hocico
    ell(md, fx - 72, hy + 26, 15, 15, PINK)   # mejillas
    ell(md, fx + 72, hy + 26, 15, 15, PINK)
    puff = p.get("puff", 0)
    if puff:
        ell(md, fx - 72, hy + 26, 15 + puff, 15 + puff, PINK)
        ell(md, fx + 72, hy + 26, 15 + puff, 15 + puff, PINK)
    img.alpha_composite(m)

    e = new()
    ed = ImageDraw.Draw(e)
    ex = look * 15
    for sgn in (-1, 1):
        x, y = fx + sgn * 42 + ex * 0.4, hy - 10
        mode = p.get("eyes", "open")
        if mode == "open":
            ell(ed, x, y, 13, 17, DARK)
            ell(ed, x + 4, y - 6, 4.2, 4.2, "#FFFFFF")
        elif mode == "big":
            ell(ed, x, y, 17, 23, DARK)
            ell(ed, x + 5, y - 8, 6, 6, "#FFFFFF")
            ell(ed, x - 5, y + 7, 2.8, 2.8, "#FFFFFF")
        elif mode == "happy":
            line(ed, [(x - 15, y + 6), (x - 8, y - 4), (x, y - 8), (x + 8, y - 4), (x + 15, y + 6)], DARK, 6)
        elif mode == "closed":
            line(ed, [(x - 15, y - 3), (x - 8, y + 5), (x, y + 8), (x + 8, y + 5), (x + 15, y - 3)], DARK, 6)
        elif mode == "slit":
            ell(ed, x, y + 4, 14, 5, DARK)
        if p.get("tears"):
            for k, off in enumerate((0, 1)):
                pass
    if p.get("tears"):
        for sgn in (-1, 1):
            x, y = fx + sgn * 44, hy + 14
            ell(ed, x, y + 18, 7, 9, TEAR)
            poly(ed, [(x - 5.5, y + 14), (x + 5.5, y + 14), (x, y + 2)], TEAR)
    # nariz
    ell(ed, fx, hy + 16, 10, 7, DARK)
    # boca
    mouth = p.get("mouth", "smile")
    my = hy + 28
    if mouth == "smile":
        line(ed, [(fx, hy + 22), (fx, my + 2)], DARK, 3.2)
        line(ed, [(fx - 15, my - 1), (fx - 8, my + 7), (fx, my + 3), (fx + 8, my + 7), (fx + 15, my - 1)], DARK, 3.2)
    elif mouth == "open":
        ell(ed, fx, my + 12, 19, 15, DARK)
        ell(ed, fx, my + 20, 12, 7, PINK)
    elif mouth == "chew":
        line(ed, [(fx - 14, my + 5), (fx - 7, my + 9), (fx, my + 5), (fx + 7, my + 9), (fx + 14, my + 5)], DARK, 3.4)
    elif mouth == "frown":
        line(ed, [(fx, hy + 22), (fx, my + 2)], DARK, 3.2)
        line(ed, [(fx - 13, my + 12), (fx - 6, my + 5), (fx + 6, my + 5), (fx + 13, my + 12)], DARK, 3.2)
    elif mouth == "o":
        line(ed, [(fx, hy + 22), (fx, my)], DARK, 3.2)
        ell(ed, fx, my + 10, 8, 9, DARK)
    img.alpha_composite(e)


# ---------------------------------------------------------------- zorrito dormido
def fox_sleep(img, p):
    br = p.get("breath", 0)
    cx = 240
    # cola enrollada al frente (se dibuja después del cuerpo)
    b = new()
    bd = ImageDraw.Draw(b)
    ell(bd, cx + 12, 368 - br, 150, 66 + br, ORANGE)
    img.alpha_composite(b)
    # orejas relajadas
    for sgn in (-1, 1):
        e = new()
        ed = ImageDraw.Draw(e)
        hx, hy = 200, 330 - br
        base = [(hx + sgn * 92, hy - 26), (hx + sgn * 30, hy - 56), (hx + sgn * 66, hy - 118)]
        poly(ed, base, ORANGE)
        dk = new()
        poly(ImageDraw.Draw(dk), base, DARK)
        dk = clip_poly(dk, [(hx + sgn * 120, hy - 130), (hx, hy - 130), (hx, hy - 98), (hx + sgn * 120, hy - 98)])
        e.alpha_composite(dk)
        poly(ed, [(hx + sgn * 76, hy - 36), (hx + sgn * 46, hy - 54), (hx + sgn * 64, hy - 94)], PINK)
        img.alpha_composite(rot(e, sgn * -14, hx + sgn * 60, hy - 30))
    # cabeza apoyada
    h = new()
    hd = ImageDraw.Draw(h)
    hx, hy = 200, 340 - br
    ell(hd, hx, hy, 96, 72, ORANGE)
    for sgn in (-1, 1):
        poly(hd, [(hx + sgn * 76, hy + 8), (hx + sgn * 112, hy + 20), (hx + sgn * 90, hy + 26), (hx + sgn * 114, hy + 40),
                  (hx + sgn * 86, hy + 42), (hx + sgn * 102, hy + 56), (hx + sgn * 68, hy + 46)], CREAM)
    img.alpha_composite(h)
    m = new()
    md = ImageDraw.Draw(m)
    ell(md, hx, hy + 24, 44, 28, CREAM)
    ell(md, hx - 62, hy + 20, 13, 13, PINK)
    ell(md, hx + 62, hy + 20, 13, 13, PINK)
    ell(md, hx, hy + 12, 9, 6.5, DARK)
    for sgn in (-1, 1):
        x, y = hx + sgn * 36, hy - 8
        line(md, [(x - 14, y - 3), (x - 7, y + 5), (x, y + 8), (x + 7, y + 5), (x + 14, y - 3)], DARK, 5.5)
    line(md, [(hx - 10, hy + 26), (hx - 4, hy + 31), (hx, hy + 27), (hx + 4, hy + 31), (hx + 10, hy + 26)], DARK, 3)
    img.alpha_composite(m)
    # cola enrollada delante
    t = new()
    td = ImageDraw.Draw(t)
    ell(td, 292, 404, 118, 32, ORANGE)
    tip = new()
    ell(ImageDraw.Draw(tip), 292, 404, 118, 32, CREAM)
    tip = clip_circle(tip, 190, 408, 46)
    t = rot(t, -6, 292, 404)
    tip = rot(tip, -6, 292, 404)
    img.alpha_composite(t)
    img.alpha_composite(tip)
    # patitas
    f = new()
    fd = ImageDraw.Draw(f)
    ell(fd, 150, 424, 26, 14, CREAM)
    ell(fd, 206, 428, 26, 14, CREAM)
    img.alpha_composite(f)


def sleepy_z(img, k):
    d = ImageDraw.Draw(img)
    for i in range(3):
        ph = (k + i * 1.4) % 4.2
        size = 16 + ph * 6
        x = 318 + ph * 22 + i * 4
        y = 250 - ph * 26
        if y < 40:
            continue
        line(d, [(x, y), (x + size, y), (x, y + size), (x + size, y + size)], CREAM, 6)


# ---------------------------------------------------------------- props
def apple(img, cx, cy, bites):
    a = new()
    ad = ImageDraw.Draw(a)
    ell(ad, cx - 14, cy, 24, 28, RED)
    ell(ad, cx + 14, cy, 24, 28, RED)
    ell(ad, cx, cy + 6, 30, 26, RED)
    bite_spots = [(cx + 26, cy - 12, 15), (cx + 22, cy + 10, 15), (cx - 24, cy - 4, 14)]
    for i in range(bites):
        bx, by, br = bite_spots[i]
        m = Image.new("L", a.size, 255)
        ImageDraw.Draw(m).ellipse([(bx - br) * S, (by - br) * S, (bx + br) * S, (by + br) * S], fill=0)
        a.putalpha(ImageChops.multiply(a.getchannel("A"), m))
    ad = ImageDraw.Draw(a)
    line(ad, [(cx, cy - 22), (cx + 3, cy - 38)], BROWN, 4)
    leaf = new()
    ell(ImageDraw.Draw(leaf), cx + 16, cy - 36, 13, 6, GREEN)
    a.alpha_composite(rot(leaf, 25, cx + 16, cy - 36))
    img.alpha_composite(a)


def crumbs(img, cx, cy, k):
    d = ImageDraw.Draw(img)
    pts = [(-46, -12, 5), (46, -22, 4), (-58, 12, 4), (58, 8, 5), (-30, 30, 3.5), (34, 34, 3.5)]
    for i, (x, y, r) in enumerate(pts):
        j = (i + k) % 2
        ell(d, cx + x * (1 + 0.18 * j), cy + y - 6 * j, r, r, CREAM if i % 2 else ORANGE)


def exclamation(img, x, y):
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([(x - 9) * S, (y - 34) * S, (x + 9) * S, (y + 14) * S], radius=9 * S, fill=YELLOW)
    ell(d, x, y + 30, 10, 10, YELLOW)


# ---------------------------------------------------------------- cuadros
def walk_params(i, frames_x, looks, calm=False):
    p = {"dx": frames_x[i], "look": looks[i]}
    odd = i % 2 == 0
    p["foot_l"], p["foot_r"] = (12, 0) if odd else (0, 12)
    p["bob"] = -4 if odd else 0
    p["tail"] = 12 if odd else -12
    p["mouth"] = "smile"
    p["eyes"] = "open"
    if calm:
        p["foot_l"], p["foot_r"] = ((8, 0) if odd else (0, 8))
        p["tail"] = 6 if odd else -6
        p["bob"] = -2 if odd else 0
    return p


def frame(n):
    """Cuadro n (1..28) como imagen RGBA a 4x."""
    night = n >= 25
    cloud_x = None if night else -70 + (n - 1) * 24.5
    img = scene(night, cloud_x, twinkle=n)
    if n <= 8:
        i = n - 1
        xs = [-60, -20, 20, 60, 60, 20, -20, -60]
        lk = [1, 1, 1, 1, -1, -1, -1, -1]
        p = walk_params(i, xs, lk)
        if n == 3:
            p["eyes"] = "closed"           # parpadeo
        fox_stand(img, p)
        d = ImageDraw.Draw(img)
        cx = 240 + p["dx"]
        for k in range(2):
            y = 330 - ((n * 34 + k * 96) % 210)
            x = cx + p["look"] * (150 + k * 20) - k * 8
            heart(d, x, y, 24 - k * 3, PINK)
    elif n <= 14:
        i = n - 9
        open_ = i % 2 == 0
        bites = [0, 1, 1, 2, 2, 3][i]
        p = {"eyes": "happy", "mouth": "open" if open_ else "chew", "puff": 0 if open_ else 4, "bob": 0 if open_ else 2,
             "tail": 10 if open_ else -10, "look": 0}
        fox_stand(img, p)
        apple(img, 240, 330, min(bites, 3))
        if not open_:
            crumbs(img, 240, 296, i)
    elif n == 15:
        p = {"dy": -46, "eyes": "happy", "mouth": "open", "tail_up": True, "foot_l": 8, "foot_r": 8, "look": 0, "bob": -2,
             "tail_side": 1}
        fox_stand(img, p)
        d = ImageDraw.Draw(img)
        for x, y, r in ((120, 200, 12), (362, 190, 14), (96, 300, 9), (388, 310, 10)):
            star4(d, x, y, r, YELLOW)
    elif n <= 21:
        i = n - 16
        xs = [-40, -10, 20, 50, 20, -10]
        lk = [1, 1, 1, 1, -1, -1]
        p = walk_params(i, xs, lk, calm=True)
        if n == 19:
            p["ear_l"], p["ear_r"] = 38, 38
            p["mouth"] = "smile"
        fox_stand(img, p)
    elif n <= 23:
        p = {"eyes": "big", "mouth": "o", "ear_up": 10, "look": 0, "tail": 0, "tail_side": 1, "squash": -1}
        fox_stand(img, p)
        if n == 22:
            exclamation(img, 372, 150)
    elif n == 24:
        p = {"eyes": "slit", "mouth": "frown", "ear_l": 44, "ear_r": 44, "tears": True, "bob": 6, "look": 0, "tail": -14,
             "tail_side": 1}
        fox_stand(img, p)
    else:
        k = n - 25
        fox_sleep(img, {"breath": [0, 3, 4, 2][k]})
        sleepy_z(img, k)
    return img


def render(n, size):
    im = frame(n).convert("RGB")
    return im.resize((size, size), Image.LANCZOS)


def main(out):
    os.makedirs(out, exist_ok=True)
    big, small = [], []
    for n in range(1, 29):
        hi = frame(n).convert("RGB")
        b = hi.resize((480, 480), Image.LANCZOS)
        s = hi.resize((320, 320), Image.LANCZOS)
        b.save(f"{out}/cuadro_{n:02d}.png")
        os.makedirs(f"{out}/widget", exist_ok=True)
        s.save(f"{out}/widget/fox_frame_{n:02d}.png", optimize=True)
        big.append(b)
        small.append(s)
    # paleta global para que no parpadee entre cuadros
    sheet = Image.new("RGB", (480 * 7, 480 * 4))
    for i, im in enumerate(big):
        sheet.paste(im, ((i % 7) * 480, (i // 7) * 480))
    pal = sheet.resize((1344, 768), Image.LANCZOS).quantize(colors=255, method=Image.MEDIANCUT, dither=Image.NONE)
    frames = [im.quantize(palette=pal, dither=Image.NONE) for im in big]
    for name, ms in (("zorrito_2s.gif", 2000), ("zorrito_rapido_0.45s.gif", 450)):
        frames[0].save(f"{out}/{name}", save_all=True, append_images=frames[1:], duration=ms, loop=0, optimize=False, disposal=1)
    print("listo:", out)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "salida_zorrito")
