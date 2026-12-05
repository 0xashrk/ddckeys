#!/usr/bin/env python3
"""Build an ICC v4 matrix/TRC display profile from chromaticities, with no dependencies.

Usage: make_icc.py OUT.icc --name NAME --red X Y --green X Y --blue X Y [--white X Y] [--gamma G]
"""
import argparse
import struct
import time

D50 = (0.9642, 1.0, 0.8249)
BRADFORD = ((0.8951, 0.2664, -0.1614), (-0.7502, 1.7135, 0.0367), (0.0389, -0.0685, 1.0296))


def matmul(a, b):
    return tuple(tuple(sum(a[i][k] * b[k][j] for k in range(3)) for j in range(3)) for i in range(3))


def matvec(m, v):
    return tuple(sum(m[i][k] * v[k] for k in range(3)) for i in range(3))


def inverse(m):
    (a, b, c), (d, e, f), (g, h, i) = m
    det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
    return (
        ((e * i - f * h) / det, (c * h - b * i) / det, (b * f - c * e) / det),
        ((f * g - d * i) / det, (a * i - c * g) / det, (c * d - a * f) / det),
        ((d * h - e * g) / det, (b * g - a * h) / det, (a * e - b * d) / det),
    )


def xy_to_xyz(x, y):
    return (x / y, 1.0, (1 - x - y) / y)


def rgb_to_xyz_matrix(red, green, blue, white):
    cols = [xy_to_xyz(*p) for p in (red, green, blue)]
    m = tuple(tuple(cols[j][i] for j in range(3)) for i in range(3))
    s = matvec(inverse(m), xy_to_xyz(*white))
    return tuple(tuple(m[i][j] * s[j] for j in range(3)) for i in range(3))


def chad(white):
    """Bradford adaptation matrix from the display white to D50."""
    src = matvec(BRADFORD, xy_to_xyz(*white))
    dst = matvec(BRADFORD, D50)
    scale = ((dst[0] / src[0], 0, 0), (0, dst[1] / src[1], 0), (0, 0, dst[2] / src[2]))
    return matmul(inverse(BRADFORD), matmul(scale, BRADFORD))


def s15(v):
    return struct.pack(">i", round(v * 65536))


def xyz_tag(xyz):
    return b"XYZ " + b"\0" * 4 + b"".join(s15(v) for v in xyz)


def mluc(text):
    data = text.encode("utf-16-be")
    return b"mluc" + b"\0" * 4 + struct.pack(">II", 1, 12) + b"enUS" + struct.pack(">II", len(data), 28) + data


def para(gamma):
    return b"para" + b"\0" * 4 + struct.pack(">HH", 0, 0) + s15(gamma)


def sf32(m):
    return b"sf32" + b"\0" * 4 + b"".join(s15(v) for row in m for v in row)


def build(name, red, green, blue, white, gamma, copyright_text):
    adapt = chad(white)
    m = matmul(adapt, rgb_to_xyz_matrix(red, green, blue, white))
    colorants = [tuple(m[i][j] for i in range(3)) for j in range(3)]
    trc = para(gamma)
    tags = [
        (b"desc", mluc(name)),
        (b"cprt", mluc(copyright_text)),
        (b"wtpt", xyz_tag(D50)),
        (b"chad", sf32(adapt)),
        (b"rXYZ", xyz_tag(colorants[0])),
        (b"gXYZ", xyz_tag(colorants[1])),
        (b"bXYZ", xyz_tag(colorants[2])),
        (b"rTRC", trc),
        (b"gTRC", trc),
        (b"bTRC", trc),
    ]
    table_size = 4 + 12 * len(tags)
    offset = 128 + table_size
    table, body, placed = [struct.pack(">I", len(tags))], b"", {}
    for sig, data in tags:
        if data in placed:  # identical TRCs share one data block
            at = placed[data]
        else:
            body += b"\0" * ((-len(body)) % 4)
            at = offset + len(body)
            placed[data] = at
            body += data
        table.append(sig + struct.pack(">II", at, len(data)))
    body += b"\0" * ((-len(body)) % 4)
    size = 128 + table_size + len(body)
    t = time.gmtime()
    header = (
        struct.pack(">I", size) + b"\0" * 4 + struct.pack(">I", 0x04300000)
        + b"mntrRGB XYZ " + struct.pack(">6H", t.tm_year, t.tm_mon, t.tm_mday, t.tm_hour, t.tm_min, t.tm_sec)
        + b"acspAPPL" + b"\0" * 4 + b"\0" * 8 + b"\0" * 8 + struct.pack(">I", 0)
        + b"".join(s15(v) for v in D50) + b"\0" * 4 + b"\0" * 16 + b"\0" * 28
    )
    assert len(header) == 128
    return header + b"".join(table) + body


def main():
    p = argparse.ArgumentParser()
    p.add_argument("out")
    p.add_argument("--name", required=True)
    p.add_argument("--red", nargs=2, type=float, required=True)
    p.add_argument("--green", nargs=2, type=float, required=True)
    p.add_argument("--blue", nargs=2, type=float, required=True)
    p.add_argument("--white", nargs=2, type=float, default=(0.3127, 0.3290))
    p.add_argument("--gamma", type=float, default=2.2)
    p.add_argument("--copyright", default="Public domain. Made with ddckeys.")
    a = p.parse_args()
    data = build(a.name, tuple(a.red), tuple(a.green), tuple(a.blue), tuple(a.white), a.gamma, a.copyright)
    with open(a.out, "wb") as f:
        f.write(data)
    print(f"wrote {a.out} ({len(data)} bytes)")


if __name__ == "__main__":
    main()
