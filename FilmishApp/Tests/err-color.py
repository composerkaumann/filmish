"""Compare decoded ProRes samples against the sRGB to Rec. 709 equations."""
from pathlib import Path
import struct
import subprocess
import tempfile


def transfer(code):
    value = code / 255
    linear = value / 12.92 if value <= 0.04045 else ((value + 0.055) / 1.055) ** 2.4
    return 4.5 * linear if linear < 0.018 else 1.099 * linear ** 0.45 - 0.099


def reference(rgb):
    red, green, blue = map(transfer, rgb)
    y = 0.2126 * red + 0.7152 * green + 0.0722 * blue
    return (round(64 + 876 * y), round(512 + 448 * (blue - y) / 0.9278),
            round(512 + 448 * (red - y) / 0.7874))


def check(folder, bits, tagged):
    colors = [(x, x, x) for x in (0, 16, 32, 64, 128, 192, 235, 255)]
    colors += [(255, 0, 0), (0, 255, 0), (0, 0, 255), (10, 90, 170)]
    row = b''.join(struct.pack('>HHH', *(v * 257 for v in c)) * 160 for c in colors)
    pixel_format = 'rgb48be' if bits == 16 else 'rgb24'
    worker = Path(__file__).resolve().parents[2] / 'filmish.sh'
    source = folder / 'bars.png'
    movie = folder / 'bars.mov'
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 'rawvideo', '-pixel_format', pixel_format,
                    '-video_size', '1920x1080', '-i', '-', '-frames:v', '1', source],
                   input=(row if bits == 16 else row[::2]) * 1080, check=True)
    if tagged:
        subprocess.run(['sips', '-e', '/System/Library/ColorSync/Profiles/sRGB Profile.icc', source],
                       check=True, stdout=subprocess.DEVNULL)
    subprocess.run(['bash', worker, '--input', folder, '--image', source.name, '--output', movie,
                    '--overwrite', '--profile', 'err', '--fps', '25', '--duration', '0.2'],
                   check=True, stdout=subprocess.DEVNULL)
    raw = subprocess.check_output(['ffmpeg', '-v', 'error', '-i', movie, '-frames:v', '1',
                                   '-pix_fmt', 'yuv422p10le', '-f', 'rawvideo', '-'])
    for index, rgb in enumerate(colors):
        pos = 540 * 1920 + index * 160 + 80
        offsets = (pos, 1920 * 1080 + pos // 2, 1920 * 1620 + pos // 2)
        actual = tuple(struct.unpack_from('<H', raw, 2 * x)[0] for x in offsets)
        expected = reference(rgb)
        # Allow a small quantization error from the lossy ProRes encoder.
        if max(abs(a - b) for a, b in zip(expected, actual)) > 2:
            raise AssertionError((bits, tagged, rgb, expected, actual))
    print(f'{bits}-bit PNG, embedded sRGB={tagged}: {len(colors)} patches passed')


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as directory:
        for depth in (8, 16):
            for embed in (False, True):
                check(Path(directory), depth, embed)
