import math, struct, zlib, os

def write_png(path, w, h, rgba_rows):
    raw = b''.join(b'\x00' + row for row in rgba_rows)
    def chunk(tag, data):
        c = tag + data
        return struct.pack('>I', len(data)) + c + struct.pack('>I', zlib.crc32(c) & 0xffffffff)
    png = b'\x89PNG\r\n\x1a\n'
    png += chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 6, 0, 0, 0))
    png += chunk(b'IDAT', zlib.compress(raw, 9))
    png += chunk(b'IEND', b'')
    with open(path, 'wb') as f:
        f.write(png)

C1 = (10, 89, 247)    # HarmonyOS blue
C2 = (49, 195, 255)   # cyan
C3 = (124, 77, 255)   # accent purple for depth

def lerp(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))

def make_icon(size, path):
    SS = 3
    S = size * SS
    bars = [0.30, 0.47, 0.64, 0.82]
    bar_w = 0.088 * S
    gap = 0.062 * S
    total_w = len(bars) * bar_w + (len(bars) - 1) * gap
    x0 = (S - total_w) / 2.0
    baseline = 0.775 * S
    r = bar_w / 2.0

    # circle ring for "signal" hint
    rc = 0.30 * S
    ccx, ccy = S * 0.5, S * 0.5

    px = [[0] * size for _ in range(size)]
    for yy in range(S):
        for xx in range(S):
            fx, fy = xx / S, yy / S
            t = (fx * 0.55 + fy * 0.45)
            base = lerp(C1, C2, t)
            if fy > 0.6:
                base = lerp(base, C3, (fy - 0.6) * 0.35)
            a = 255
            # bars
            for i, hf in enumerate(bars):
                bx = x0 + i * (bar_w + gap)
                by0 = baseline - hf * S * 0.86
                by1 = baseline
                cx = min(max(xx, bx + r), bx + bar_w - r)
                cy = min(max(yy, by0 + r), by1 - r)
                if math.hypot(xx - cx, yy - cy) <= r:
                    # slight inner gradient on bar
                    shade = 1.0 - 0.06 * (yy - by0) / max(1.0, by1 - by0)
                    base = (255 * shade, 255 * shade, 255 * shade)
                    break
            acc = px[yy // SS][xx // SS]
            if isinstance(acc, int):
                acc = [0.0, 0.0, 0.0, 0.0]
            acc[0] += base[0]
            acc[1] += base[1]
            acc[2] += base[2]
            acc[3] += a
            px[yy // SS][xx // SS] = acc

    n = SS * SS
    rows = []
    for y in range(size):
        row = bytearray()
        for x in range(size):
            p = px[y][x]
            row += bytes((int(p[0] / n), int(p[1] / n), int(p[2] / n), int(p[3] / n)))
        rows.append(bytes(row))
    write_png(path, size, size, rows)
    print('wrote', path, size)

base = os.path.dirname(os.path.abspath(__file__))
make_icon(216, os.path.join(base, 'app_icon_216.png'))
make_icon(512, os.path.join(base, 'app_icon_512.png'))
