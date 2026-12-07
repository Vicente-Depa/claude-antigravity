#!/usr/bin/env python3
"""Render demo/run.json (a real recording from demo/record.sh) as demo/demo.gif. Needs Pillow.

Replays the recorded run: commands are typed, each job's timer runs to its real duration
(sped up), and outputs appear in real completion order, verbatim except markdown links are
shortened to their text.
"""
import json, os, re, textwrap
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
COLS, ROWS, FS, PAD = 110, 37, 15, 14
BG, FG, DIM, GREEN, YEL = "#1e1e2e", "#cdd6f4", "#7f849c", "#a6e3a1", "#f9e2af"
FAMILY = {"hydrogen": "#89dceb", "neon": "#89b4fa", "carbon": "#cba6f7"}
SPIN = "⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏"
SPEED = 8.0  # recorded seconds per GIF second

font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf", FS)
CW, LH = font.getlength("M"), int(FS * 1.45)
W, H = int(PAD * 2 + CW * COLS), PAD * 2 + LH * ROWS

jobs = json.load(open(os.path.join(HERE, "run.json")))
for j in jobs:
    j["model"] = re.search(r"\[agy · (\S+)", j["out"]).group(1)
    j["family"] = j["model"].split("-")[2]
    j["out"] = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", j["out"]).rstrip()


def wrap(text, color):
    lines = []
    for para in text.split("\n"):
        c = DIM if para.startswith("[agy ·") or para == "---" else color
        lines += [(l, c) for l in (textwrap.wrap(para, COLS - 2) or [""])]
    return lines


def frame(lines):
    im = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(im)
    for i, segs in enumerate(lines[-ROWS:]):
        x = PAD
        for text, color in (segs if isinstance(segs, list) else [segs]):
            d.text((x, PAD + i * LH), text, font=font, fill=color)
            x += CW * len(text)
    return im


cmds = ['agy-run --task %-7s <<< "%s" &' % (j["task"], j["q"]) for j in jobs] + ["wait"]
frames, durs = [], []
def add(lines, ms):
    frames.append(frame(lines)); durs.append(ms)

typed = [[("# 3 Gemini 4 tasks in parallel, each routed to a model family by task type", DIM)], ("", FG)]
add(typed, 900)
for c in cmds:  # typing
    for k in range(0, len(c) + 1, 6):
        add(typed + [[("$ ", GREEN), (c[:k], FG)]], 35)
    typed = typed + [[("$ ", GREEN), (c, FG)]]
add(typed, 400)

order = sorted(range(len(jobs)), key=lambda i: jobs[i]["secs"])
end = max(j["secs"] for j in jobs)
t, n = 0.0, 0
while True:
    status = []
    for j in jobs:
        done = t >= j["secs"]
        mark = ("✔", GREEN) if done else (SPIN[n % len(SPIN)], YEL)
        secs = j["secs"] if done else t
        status.append([("  ", FG), mark, (" %-10s" % j["family"], FAMILY.get(j["family"], FG)),
                       ("%-8s %4.0fs" % (j["task"], secs), FG if done else DIM)])
    outs = []
    for i in order:
        if t >= jobs[i]["secs"]:
            outs += [("", FG), [("── %s · %s " % (jobs[i]["task"], jobs[i]["family"]), FAMILY.get(jobs[i]["family"], FG))]]
            outs += wrap(jobs[i]["out"], FG)
    add(typed + [("", FG)] + status + outs, 4500 if t >= end else int(1000 / SPEED * 1.0))
    if t >= end:
        break
    t, n = min(t + 1.0, end), n + 1

out = os.path.join(HERE, "demo.gif")
frames[0].save(out, save_all=True, append_images=frames[1:], duration=durs, loop=0, optimize=True)
print("%s: %d frames, %.1fs, %dx%d, %.0f KB" % (out, len(frames), sum(durs) / 1000, W, H, os.path.getsize(out) / 1024))
