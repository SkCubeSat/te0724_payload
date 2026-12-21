"""Compare a float ANN and an event-ordered Q8.8 SNN on validation masks."""
import argparse
import csv
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw


def quantize(a):
    if not np.isfinite(a).all():
        raise ValueError("Nonfinite weight")
    return np.clip(np.rint(a.astype(np.float64) * 256), -32768, 32767).astype(np.int32)


def load(path):
    shapes = {"conv1.weight": (6, 3, 3, 3), "conv1.bias": (6,),
              "conv2.weight": (6, 6, 3, 3), "conv3.weight": (1, 6, 1, 1)}
    with np.load(path) as archive:
        if set(archive.files) != set(shapes):
            raise ValueError(f"Expected the bias-enabled model {list(shapes)}, got {archive.files}")
        weights = [archive[k] for k in shapes]
    for a, shape in zip(weights, shapes.values()):
        if a.shape != shape:
            raise ValueError(f"Expected {shape}, got {a.shape}")
    return weights


def neighborhoods(x):
    h, w = x.shape[:2]
    padded = np.pad(x, ((1, 1), (1, 1), (0, 0)))
    for ky in range(3):
        for kx in range(3):
            yield ky, kx, padded[ky:ky+h, kx:kx+w]


def ann(rgb, weights):
    w1, b1, w2, head = weights
    x = rgb.astype(np.float32) / 255
    for weight, bias in [(w1, b1), (w2, 0)]:
        out = np.zeros((*x.shape[:2], 6), dtype=np.float32)
        out += bias
        for ky, kx, patch in neighborhoods(x):
            out += patch @ weight[:, :, ky, kx].T
        x = np.maximum(out, 0)
    return (x @ head[0, :, 0, 0]) >= 0


def update(v, delta, spikes, threshold):
    total = v + delta
    fired = total > threshold
    spikes += fired
    v[:] = np.where(fired, 0, np.maximum(-32768, total))


def layer(events, v, weight, bias, threshold):
    # For each destination the source order is y, x, channel. Independent
    # destination neurons run in parallel. Repeated input spikes stay separate.
    spikes = np.zeros_like(v)
    if bias is not None:
        update(v, bias, spikes, threshold)
    for ky, kx, patch in neighborhoods(events):
        for c in range(events.shape[2]):
            counts = patch[:, :, c]
            for n in range(int(counts.max())):
                active = (counts > n)[:, :, None]
                update(v, active * weight[:, c, ky, kx], spikes, threshold)
    return spikes


def snn(rgb, q, ticks, th1, th2):
    w1, b1, w2, head = q
    v1 = np.zeros((*rgb.shape[:2], 6), dtype=np.int32)
    v2 = np.zeros_like(v1)
    input_q = rgb.astype(np.int64)
    n1, n2 = np.zeros_like(v1), np.zeros_like(v2)
    for tick in range(ticks):
        events = (tick+1)*input_q//255 - tick*input_q//255
        s1 = layer(events, v1, w1, b1, th1)
        s2 = layer(s1, v2, w2, None, th2)
        n1 += s1
        n2 += s2
    score = n2.astype(np.int64) @ head[0, :, 0, 0]
    return score, v1, n1, n2


def index(folder):
    result = {}
    for path in sorted(folder.iterdir()):
        if path.suffix.lower() in {".png", ".jpg", ".jpeg", ".tif", ".tiff", ".bmp"}:
            if path.stem in result:
                raise ValueError(f"Duplicate stem {path.stem}")
            result[path.stem] = path
    return result


def iou(a, b):
    union = (a | b).sum()
    return float((a & b).sum() / union) if union else 1.0


def preview(rgb, truth, baseline, pred, path):
    h, w = truth.shape
    canvas = Image.new("RGB", (w*4*3, h*3+22), "white")
    draw = ImageDraw.Draw(canvas)
    for i, (name, arr) in enumerate(zip(["RGB", "Label", "ANN", "SNN"], [rgb, truth, baseline, pred])):
        tile = Image.fromarray(arr if i == 0 else arr.astype("uint8") * 255)
        canvas.paste(tile.resize((w*3,h*3), Image.Resampling.NEAREST), (i*w*3,22))
        draw.text((i*w*3+2,2), name, fill="black")
    canvas.save(path)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--weights", type=Path, default=Path("outputs3_conv1_bias/ann_weights.npz"))
    p.add_argument("--valid", type=Path, default=Path("cnn_nunet_cloud_data/Data/Train_data/4864_4864/valid"))
    p.add_argument("--frame", default="58", help="Image stem or 'all'")
    p.add_argument("--out", type=Path, default=Path("snn_eval"))
    p.add_argument("--ticks", type=int, default=10)
    p.add_argument("--th1", type=int, default=256)
    p.add_argument("--th2", type=int, default=256)
    args = p.parse_args()
    if not (1 <= args.ticks <= 10000 and all(1 <= t <= 32767 for t in [args.th1,args.th2])):
        p.error("Expected 1..10000 ticks and positive int16 thresholds")
    weights = load(args.weights)
    q = [quantize(a) for a in weights]
    images, labels = index(args.valid/"image"), index(args.valid/"label")
    if not images or images.keys() != labels.keys():
        raise ValueError("Expected matching validation image and label stems")
    args.out.mkdir(parents=True, exist_ok=True)
    rows = []
    for stem in (images if args.frame == "all" else [args.frame]):
        with Image.open(images[stem]) as im:
            rgb = np.array(im.convert("RGB"))
        with Image.open(labels[stem]) as im:
            label = np.array(im.convert("L"))
        if rgb.shape != (48,64,3) or label.shape != (48,64):
            raise ValueError(f"Expected 64x48 pair: {stem}")
        truth = label > 0 if label.max() <= 1 else label >= 128
        base = ann(rgb, weights)
        score, v1, n1, n2 = snn(rgb, q, args.ticks, args.th1, args.th2)
        pred = score >= 0
        rows.append(dict(frame=stem, ann_iou=iou(base,truth), snn_iou=iou(pred,truth),
                         snn_cloud=pred.mean(), zero_score=(score==0).mean(),
                         layer1_spikes=int(n1.sum()), layer2_spikes=int(n2.sum())))
        if stem == "58" or args.frame != "all":
            preview(rgb,truth,base,pred,args.out/f"{stem}_comparison.png")
            Image.fromarray(pred.astype("uint8")*255).save(args.out/f"{stem}_mask.png")
        if stem == "58":
            print(f"frame 58 conv1 (24,32,0): membrane={v1[24,32,0]}, spikes={n1[24,32,0]}")
    with (args.out/"metrics.csv").open("w", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=rows[0])
        writer.writeheader()
        writer.writerows(rows)
    print(f"{len(rows)} images; " + ", ".join(f"{k}={np.mean([r[k] for r in rows]):.4f}"
          for k in ("ann_iou","snn_iou","snn_cloud","zero_score")))


if __name__ == "__main__":
    main()
