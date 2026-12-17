"""Bake the approved HUD lettering into classic Warcraft III alpha textures."""
from pathlib import Path
from struct import pack, pack_into

from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageOps

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "Build/vendor/assets/war3mapUI/jiudou_streak/assets"
FONTS = Path("C:/Windows/Fonts")
TITLES = {
    0: "连杀中",
    10: "初露锋芒",
    30: "势不可挡",
    50: "锋芒毕露",
    100: "狂热",
    200: "横扫九域",
}


def skew(mask, slant, baseline):
    return mask.transform(mask.size, Image.Transform.AFFINE, (1, slant, -slant * baseline, 0, 1, 0),
                          Image.Resampling.BICUBIC)


def ink(canvas, mask, color, offset=(0, 0)):
    layer = Image.new("RGBA", mask.size, color)
    layer.putalpha(mask)
    canvas.alpha_composite(layer, offset)


def title(text):
    mask = Image.new("L", (476, 120))
    draw = ImageDraw.Draw(mask)
    font = ImageFont.truetype(FONTS / "simkai.ttf", 106)
    left, top, _, _ = draw.textbbox((0, 0), text, font, stroke_width=1)
    draw.text((13 - left, 7 - top), text, font=font, fill=255, stroke_width=1)
    mask = skew(mask, 0.09, 99)
    canvas = Image.new("RGBA", mask.size)
    ink(canvas, mask.filter(ImageFilter.GaussianBlur(3)), (19, 17, 21), (2, 6))
    ink(canvas, mask, (91, 41, 18), (2, 5))
    gold = ImageOps.colorize(Image.linear_gradient("L"), "#fff2be", "#ffc467").resize(mask.size).convert("RGBA")
    gold.putalpha(mask)
    canvas.alpha_composite(gold)
    return canvas


def digits(digit):
    mask = Image.new("L", (100, 152))
    draw = ImageDraw.Draw(mask)
    draw.text((45, 137), digit, font=ImageFont.truetype(FONTS / "impact.ttf", 147), anchor="ms", fill=255)
    mask = skew(mask, 0.15, 137)
    canvas = Image.new("RGBA", mask.size)
    ink(canvas, mask.filter(ImageFilter.GaussianBlur(3)), (8, 14, 23), (0, 4))
    ink(canvas, mask, (255, 248, 232))
    return canvas


def suffix():
    mask = Image.new("L", (108, 56))
    ImageDraw.Draw(mask).text((4, 49), "连杀", font=ImageFont.truetype(FONTS / "msyhbd.ttc", 45), anchor="ls", fill=255)
    mask = skew(mask, 0.12, 49)
    canvas = Image.new("RGBA", mask.size)
    ink(canvas, mask.filter(ImageFilter.GaussianBlur(2)), (7, 17, 28), (0, 2))
    ink(canvas, mask, (243, 249, 255))
    return canvas


def plate():
    canvas = Image.new("RGBA", (480, 132))
    draw = ImageDraw.Draw(canvas)
    draw.rounded_rectangle((0, 0, 479, 131), radius=9, fill=(13, 25, 34, 247), outline=(151, 111, 55, 255), width=2)
    draw.line((2, 8, 2, 123), fill=(190, 136, 71, 255), width=3)
    draw.line((24, 58, 455, 58), fill=(133, 102, 65, 110), width=1)
    return canvas


def bar(left, right):
    size = (332, 18)
    mask = Image.new("L", size)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, size[0] - 1, size[1] - 1), radius=4, fill=255)
    gradient = Image.linear_gradient("L").transpose(Image.Transpose.ROTATE_90).resize(size)
    canvas = ImageOps.colorize(gradient, left, right).convert("RGBA")
    canvas.putalpha(mask)
    return canvas


def save(name, canvas, side):
    # Square source textures use the HUD frame's aspect ratio at render time.
    texture = canvas.resize((side, side), Image.Resampling.LANCZOS)
    colors = texture.convert("RGB").quantize(colors=256, dither=Image.Dither.NONE)
    palette = colors.getpalette()
    palette += [0] * (768 - len(palette))
    data = bytearray(1180)
    data[:28] = pack("<4s6I", b"BLP1", 1, 8, side, side, 3, 1)
    for index in range(256):
        start = 156 + 4 * index
        data[start:start + 4] = bytes(palette[3 * index:3 * index + 3][::-1] + [255])
    for level in range(side.bit_length()):
        size = side >> level
        mip = texture if level == 0 else texture.resize((size, size), Image.Resampling.LANCZOS)
        indices = colors if level == 0 else mip.convert("RGB").quantize(palette=colors, dither=Image.Dither.NONE)
        pack_into("<I", data, 28 + 4 * level, len(data))
        pack_into("<I", data, 92 + 4 * level, 2 * size * size)
        data.extend(indices.tobytes())
        data.extend(mip.getchannel("A").tobytes())
    (OUTPUT / f"{name}.blp").write_bytes(data)


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    for index, text in TITLES.items():
        save(f"title-{index}", title(text), 256)
    for digit in "0123456789":
        save(f"digit-{digit}", digits(digit), 128)
    save("suffix", suffix(), 128)
    save("plate", plate(), 256)
    save("track", bar("#374349", "#374349"), 128)
    save("fill", bar("#94643e", "#ffe5a5"), 128)
    save("fill-low", bar("#9b3d29", "#ffa177"), 128)


if __name__ == "__main__":
    main()
