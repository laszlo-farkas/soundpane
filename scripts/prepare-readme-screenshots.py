#!/usr/bin/env python3
"""Prepare clean README screenshots from the original captures (Pillow required)."""
import argparse
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('source_directory', type=Path)
args = parser.parse_args()
output = Path(__file__).resolve().parents[1] / 'docs/screenshots'
shapes = {
    'audio-panel-cropped': ('21.38.50', [(1,24,401,487,20), (142,-4,182,21,12)]),
    'general-settings-cropped': ('21.38.58', [(6,1,816,641,17)]),
    'pinned-apps-cropped': ('21.39.05', [(1,0,813,641,17)]),
    'updates-cropped': ('21.39.12', [(4,2,815,644,17)]),
}
for name, (stamp, windows) in shapes.items():
    source = Image.open(args.source_directory / f'Screenshot 2026-12-02 at {stamp}.png').convert('RGBA')
    mask = Image.new('L', (source.width*4,source.height*4))
    draw = ImageDraw.Draw(mask)
    for left,top,right,bottom,radius in windows:
        draw.rounded_rectangle((left*4,top*4,right*4,bottom*4), radius=radius*4, fill=255)
    mask = mask.resize(source.size,Image.Resampling.LANCZOS).point(lambda alpha: 0 if alpha<8 else alpha)
    source.putalpha(ImageChops.multiply(source.getchannel('A'),mask))
    isolated = source.crop(source.getbbox())
    padded = Image.new('RGBA',(isolated.width+24,isolated.height+24))
    padded.alpha_composite(isolated,(12,12))
    padded.save(output / f'{name}.png', optimize=True, icc_profile=source.info.get('icc_profile'))
    print(name,padded.size)
