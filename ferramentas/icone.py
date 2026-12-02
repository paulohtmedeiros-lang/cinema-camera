# Desenha o ícone do app (1024x1024) sem bibliotecas externas.
# Fundo grafite, anel claro, centro escuro e ponto vermelho. Roda na compilação.
import math, struct, zlib, sys, os

S = 1024
SS = 2  # amostras por eixo (suaviza as bordas)
out = sys.argv[1] if len(sys.argv) > 1 else "icon-1024.png"

def color(x, y):
    cx = cy = S / 2
    d = math.hypot(x - cx, y - cy)
    # fundo com leve brilho no alto
    t = min(1.0, math.hypot(x - cx, y - S * 0.38) / (S * 0.75))
    bg = (42 + (11 - 42) * t, 42 + (11 - 42) * t, 44 + (12 - 44) * t)
    if d <= 92:
        return (255, 69, 58)
    if d <= 196:
        return (21, 21, 22)
    if 253 <= d <= 283:
        return (242, 242, 240)
    return bg

rows = []
for y in range(S):
    row = bytearray([0])
    for x in range(S):
        r = g = b = 0.0
        for sy in range(SS):
            for sx in range(SS):
                c = color(x + (sx + 0.5) / SS, y + (sy + 0.5) / SS)
                r += c[0]; g += c[1]; b += c[2]
        n = SS * SS
        row += bytes((int(r / n), int(g / n), int(b / n)))
    rows.append(bytes(row))

raw = b"".join(rows)
def chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", S, S, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
with open(out, "wb") as f:
    f.write(png)
print("ícone gerado:", out)
