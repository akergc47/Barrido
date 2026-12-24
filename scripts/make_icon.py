from PIL import Image, ImageDraw
S = 3072
top, bot = (124, 92, 255), (78, 47, 208)
img = Image.new('RGB', (S, S))
d = ImageDraw.Draw(img)
for y in range(S):
    t = y / S
    d.line([(0, y), (S, y)], fill=tuple(int(a + (b - a) * t) for a, b in zip(top, bot)))

def card(angle, fill, dx):
    layer = Image.new('RGBA', (S, S))
    ImageDraw.Draw(layer).rounded_rectangle([960, 720, 2112, 2280], 190, fill=fill)
    layer = layer.rotate(angle, resample=Image.BICUBIC, center=(1536, 2500))
    img.paste(layer, (dx, 0), layer)

card(17, (255, 255, 255, 110), -40)
card(-17, (255, 255, 255, 110), 40)
card(0, (255, 255, 255, 255), 0)
d = ImageDraw.Draw(img)
d.line([(1270, 1500), (1470, 1710), (1830, 1290)], fill=(21, 128, 61), width=150, joint='curve')
for x, y in [(1270, 1500), (1830, 1290)]:
    d.ellipse([x - 75, y - 75, x + 75, y + 75], fill=(21, 128, 61))
img.resize((1024, 1024), Image.LANCZOS).save('App/Assets.xcassets/AppIcon.appiconset/icon.png')
