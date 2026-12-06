import argparse
import os
import struct
import sys
import zlib

BG = (0x19, 0x1C, 0x22)
HAT = (0xF2, 0xF4, 0xF7)
BAND = (0x19, 0x1C, 0x22)


def quad(p0, p1, p2, steps=24):
    out = []
    for i in range(1, steps + 1):
        t = i / steps
        a = (1 - t) * (1 - t)
        b = 2 * (1 - t) * t
        c = t * t
        out.append((a * p0[0] + b * p1[0] + c * p2[0], a * p0[1] + b * p1[1] + c * p2[1]))
    return out


def hat_polygon():
    pts = [(120, 260)]
    pts += quad((120, 260), (138, 145), (256, 156))
    pts += quad((256, 156), (374, 145), (392, 260))
    pts.append((428, 315))
    pts += quad((428, 315), (256, 365), (84, 315))
    return pts


def band_polyline():
    return [(120, 260)] + quad((120, 260), (256, 292), (392, 260))


def inside(poly, x, y):
    c = False
    n = len(poly)
    j = n - 1
    for i in range(n):
        xi, yi = poly[i]
        xj, yj = poly[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi:
            c = not c
        j = i
    return c


def seg_dist2(px, py, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    l2 = dx * dx + dy * dy
    t = 0.0 if l2 == 0 else max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / l2))
    qx, qy = ax + t * dx - px, ay + t * dy - py
    return qx * qx + qy * qy


def render(size, ss=4):
    hat = hat_polygon()
    band = band_polyline()
    half_w = 9.0
    scale = 512.0 / size
    margin = 0.0
    radius = 0.22 * 512
    rows = []
    for y in range(size):
        row = bytearray()
        for x in range(size):
            acc = [0.0, 0.0, 0.0, 0.0]
            for sy in range(ss):
                for sx in range(ss):
                    u = (x + (sx + 0.5) / ss) * scale
                    v = (y + (sy + 0.5) / ss) * scale
                    cx = min(max(u, radius + margin), 512 - radius - margin)
                    cy = min(max(v, radius + margin), 512 - radius - margin)
                    if (u - cx) ** 2 + (v - cy) ** 2 > radius * radius:
                        continue
                    col = BG
                    hv = v + 6
                    if inside(hat, u, hv):
                        col = HAT
                        if 240 <= hv <= 300:
                            for i in range(len(band) - 1):
                                if seg_dist2(u, hv, *band[i], *band[i + 1]) <= half_w * half_w:
                                    col = BAND
                                    break
                    acc[0] += col[0]
                    acc[1] += col[1]
                    acc[2] += col[2]
                    acc[3] += 255
            n = ss * ss
            a = acc[3] / n
            if a > 0:
                f = 255.0 / acc[3]
                row += bytes((int(acc[0] * f + 0.5), int(acc[1] * f + 0.5), int(acc[2] * f + 0.5), int(a + 0.5)))
            else:
                row += b"\0\0\0\0"
        rows.append(bytes(row))
    return rows


def png_bytes(size, rows):
    raw = b"".join(b"\0" + r for r in rows)

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def ico_bytes(images):
    header = struct.pack("<HHH", 0, 1, len(images))
    offset = 6 + 16 * len(images)
    entries = b""
    data = b""
    for size, png in images:
        d = 0 if size >= 256 else size
        entries += struct.pack("<BBBBHHII", d, d, 0, 0, 1, 32, len(png), offset + len(data))
        data += png
    return header + entries + data


def main(argv=None):
    p = argparse.ArgumentParser(description="InkBeat icon generator")
    p.add_argument("--ico", required=True)
    p.add_argument("--preview")
    a = p.parse_args(argv)
    images = []
    for s in (16, 20, 24, 32, 40, 48, 64, 128, 256):
        images.append((s, png_bytes(s, render(s, 4 if s <= 64 else 2))))
    os.makedirs(os.path.dirname(os.path.abspath(a.ico)), exist_ok=True)
    with open(a.ico, "wb") as f:
        f.write(ico_bytes(images))
    if a.preview:
        with open(a.preview, "wb") as f:
            f.write(images[-1][1])
    print(f"wrote {a.ico} ({len(images)} sizes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
