"""Mask all pixels outside a configured polygon before sending a region to vision."""
from io import BytesIO
import json
from pathlib import Path

def regions(jpeg, profile):
    from PIL import Image, ImageDraw
    with Image.open(BytesIO(jpeg)) as im:
        im=im.convert('RGB')
        out={}
        for key in ['soil','road']:
            pts=profile.get(key) or []
            if len(pts)<3: continue
            if not all(len(p)==2 and all(0<=v<=1 for v in p) for p in pts):
                raise ValueError('Invalid camera region')
            xy=[(round(x*(im.width-1)),round(y*(im.height-1))) for x,y in pts]
            mask=Image.new('L',im.size,0)
            ImageDraw.Draw(mask).polygon(xy,fill=255)
            roi=Image.composite(im,Image.new('RGB',im.size,(128,128,128)),mask).crop(mask.getbbox())
            roi.thumbnail((800,600))
            buf=BytesIO();roi.save(buf,'JPEG',quality=87);out[key]=buf.getvalue()
        return out

def camera_profile():
    return json.loads((Path(__file__).resolve().parents[1]/'web/engineering/calibration.json').read_text())


def privacy_copy(jpeg, profile, bottom_fraction=0.0):
    """PDPA: copy of the frame for STORAGE with the road area blurred (people, faces, number plates).
    The original stays in memory only for the AI check. Uses the calibrated road polygon; if none is
    set, blurs the bottom `bottom_fraction` of the image (0 = nothing to blur → original returned)."""
    from PIL import Image, ImageDraw, ImageFilter
    pts = (profile or {}).get('road') or []
    with Image.open(BytesIO(jpeg)) as im:
        im = im.convert('RGB')
        mask = Image.new('L', im.size, 0)
        if len(pts) >= 3:
            ImageDraw.Draw(mask).polygon([(round(x*(im.width-1)), round(y*(im.height-1))) for x, y in pts], fill=255)
        elif bottom_fraction > 0:
            ImageDraw.Draw(mask).rectangle([0, round(im.height*(1-bottom_fraction)), im.width, im.height], fill=255)
        else:
            return jpeg
        blurred = im.filter(ImageFilter.GaussianBlur(radius=max(6, im.width // 60)))
        out = Image.composite(blurred, im, mask.filter(ImageFilter.GaussianBlur(3)))
        buf = BytesIO(); out.save(buf, 'JPEG', quality=85)
        return buf.getvalue()


def ssim(jpeg_a, jpeg_b, size=(320, 240)):
    """Structural Similarity (Wang et al. 2004) between two JPEGs, 0..1 (1 = identical structure).
    Grey-scale, resized to the same size, 11x11 Gaussian window (sigma 1.5), C1/C2 from the paper.
    Deterministic and explainable: a low score vs the DRY reference means the scene's structure changed
    (moved soil, debris, water sheet). Lighting changes lower it a little, so it is evidence, not an alarm on its own."""
    import numpy as np
    from PIL import Image
    def grey(j):
        with Image.open(BytesIO(j)) as im:
            return np.asarray(im.convert('L').resize(size), dtype=np.float64)
    a, b = grey(jpeg_a), grey(jpeg_b)
    x = np.arange(11) - 5
    g = np.exp(-(x ** 2) / (2 * 1.5 ** 2)); g /= g.sum()
    def blur(m):
        m = np.apply_along_axis(lambda r: np.convolve(r, g, mode='valid'), 1, m)
        return np.apply_along_axis(lambda c: np.convolve(c, g, mode='valid'), 0, m)
    C1, C2 = (0.01 * 255) ** 2, (0.03 * 255) ** 2
    mu_a, mu_b = blur(a), blur(b)
    saa, sbb, sab = blur(a * a) - mu_a ** 2, blur(b * b) - mu_b ** 2, blur(a * b) - mu_a * mu_b
    s = ((2 * mu_a * mu_b + C1) * (2 * sab + C2)) / ((mu_a ** 2 + mu_b ** 2 + C1) * (saa + sbb + C2))
    return float(max(0.0, min(1.0, s.mean())))
