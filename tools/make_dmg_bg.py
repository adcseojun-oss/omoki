# 맥 DMG 창 배경 (오목이 → 응용 프로그램 화살표) 만들기: python3 tools/make_dmg_bg.py
import math
from PIL import Image, ImageDraw, ImageFont
W, H, S = 660, 420, 2           # 창 크기(포인트), 2배로 그려요
F = '/usr/share/fonts/opentype/noto/NotoSansCJK-%s.ttc'
def font(w, size): return ImageFont.truetype(F % w, size * S, index=1)   # index 1 = KR

img = Image.new('RGB', (W * S, H * S))
d = ImageDraw.Draw(img)
for y in range(H * S):                      # 은은한 세로 그라데이션
    t = y / (H * S)
    c = tuple(int(a + (b - a) * t) for a, b in zip((250, 251, 254), (236, 241, 250)))
    d.line([(0, y), (W * S, y)], fill=c)

def ctext(y, s, f, fill):
    w = d.textlength(s, font=f); d.text(((W * S - w) / 2, y * S), s, font=f, fill=fill)

ctext(34, '오목이 설치', font('Bold', 24), (28, 33, 48))
ctext(72, '왼쪽 오목이를 오른쪽 Applications 폴더로 끌어다 놓으세요', font('Regular', 13), (100, 107, 122))

# 아이콘 자리 (create-dmg 와 같은 좌표): 오목이 165,205 / Applications 495,205
for cx in (165, 495):
    r = 78
    d.rounded_rectangle([(cx - r) * S, (205 - r) * S, (cx + r) * S, (205 + r + 26) * S], radius=22 * S, fill=(255, 255, 255), outline=(225, 230, 240), width=2)

# 화살표: 살짝 위로 휘는 점선 + 머리
blue = (66, 99, 235)
x0, x1, y0, bend = 262, 398, 205, 26
pts = [(x0 + (x1 - x0) * t, y0 - bend * math.sin(math.pi * t)) for t in [i / 60 for i in range(61)]]
for i in range(0, 60, 4):
    a, b = pts[i], pts[min(i + 2, 60)]
    d.line([(a[0] * S, a[1] * S), (b[0] * S, b[1] * S)], fill=blue, width=5 * S)
ex, ey = pts[-1]; px, py = pts[-4]
ang = math.atan2(ey - py, ex - px)
hl = 16
head = [(ex + 6 * math.cos(ang), ey + 6 * math.sin(ang)),
        (ex - hl * math.cos(ang - 0.5), ey - hl * math.sin(ang - 0.5)),
        (ex - hl * math.cos(ang + 0.5), ey - hl * math.sin(ang + 0.5))]
d.polygon([(x * S, y * S) for x, y in head], fill=blue)
ctext(150, '끌어다 놓기', font('Medium', 12), blue)

# 아래 안내
d.rounded_rectangle([60 * S, 336 * S, (W - 60) * S, 392 * S], radius=12 * S, fill=(255, 255, 255), outline=(225, 230, 240), width=2)
ctext(344, '처음 열 때: 응용 프로그램 폴더에서 오목이를 우클릭 → [열기]', font('Medium', 12), (28, 33, 48))
ctext(366, '열리면 사용 방법과 로그인 안내가 나와요', font('Regular', 11), (100, 107, 122))

img.save('mac/dmg/background@2x.png')
img.resize((W, H), Image.LANCZOS).save('mac/dmg/background.png')
print('ok')
