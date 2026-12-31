#!/usr/bin/env python3
"""Reads the map's endurance journey (#3128) and says what grew.

    python3 -I dev/performance/map-endurance.py RUN [RUN]      one run, or two builds compared
        --html FILE      the curves (one self-contained page)
        --reference      one Markdown row a run, for the table in README.md

A RUN is the journey's .jsonl file, or a console log holding its "[map-load] "
lines. No dependency: Python 3.9 or later.
"""
import argparse
import html
import json
import sys

MARK = "[map-load] "

# key, title, unit, whether a higher number is better, digits
MEASURES = [
    ("movingFPS", "Frames a second while the map moves", "fps", True, 0),
    ("movingWorst", "Slowest 1 % of those frames", "ms", False, 1),
    ("movingHitch", "Time lost to late frames", "ms/s", False, 1),
    ("postsBlock", "Longest turn given to posts coming or going", "ms", False, 1),
    ("mainThread", "Main thread, whole minute", "ms/s", False, 0),
    ("gpuMean", "GPU time a frame, map moving", "ms", False, 2),
    ("facesMean", "Faces' own code a frame", "ms", False, 2),
    ("placementP95", "One layout of the faces, slowest 5 %", "ms", False, 1),
    ("walked", "Posts walked to draw a frame", "posts", False, 0),
    ("stillClipFPS", "Frames drawn, still, a clip heard", "fps", False, 0),
    ("stillQuietFPS", "Frames drawn, still, no moving picture", "fps", False, 0),
    ("stillCalmFPS", "Frames drawn, still, untouched for 30 s", "fps", False, 0),
    ("memory", "Memory", "MB", False, 0),
    ("memoryPeak", "Memory, peak since the launch", "MB", False, 0),
    ("thermal", "Thermal level (0 nominal, 3 critical)", "", False, 0),
]


def read(path):
    """The run's header and its lines, one a minute."""
    header, lines = {}, []
    with open(path, encoding="utf-8", errors="replace") as file:
        for raw in file:
            text = raw.strip()
            if MARK in text:
                text = text.split(MARK, 1)[1]
            if not text.startswith("{"):
                continue
            try:
                entry = json.loads(text)
            except json.JSONDecodeError:
                continue
            if "minute" in entry:
                lines.append(entry)
            elif "label" in entry:
                header, lines = entry, []
    if not lines:
        sys.exit(f"{path}: no minute was logged")
    return header, lines


def mean(values):
    return sum(values) / len(values)


def ends(lines, key):
    """The start (minutes 2 to 4) and the end (the last three): a first minute
    decodes everything for the first time. -1 is "not measured"."""
    values = [line[key] for line in lines if line.get(key, -1) >= 0]
    if not values:
        return None
    start = values[1:4] if len(values) >= 7 else values[:1]
    end = values[-3:] if len(values) >= 7 else values[-1:]
    return mean(start), mean(end)


def rising(lines):
    """The counts that never come back: every one of the last three minutes
    above every one of the minutes 2 to 4."""
    if len(lines) < 7:
        return []
    names = sorted({name for line in lines for name in line["counts"]})
    held = []
    for name in names:
        values = [line["counts"].get(name, 0) for line in lines]
        if min(values[-3:]) > max(values[1:4]):
            held.append((name, round(mean(values[1:4])), values[-1]))
    return held


def number(value, digits):
    return f"{value:,.{digits}f}"


def title(header):
    return f"{header.get('label', '?')} ({header.get('build', '?')}, {header.get('device', '?')}, iOS {header.get('system', '?')})"


def report(header, lines):
    print(f"{title(header)}: {len(lines)} minutes")
    print(f"  {'':44}{'start':>10}{'end':>10}{'change':>9}")
    for key, name, unit, _, digits in MEASURES:
        pair = ends(lines, key)
        if pair is None:
            print(f"  {name:44}{'not measured':>20}")
            continue
        start, end = pair
        change = f"{(end - start) / start * 100:+.0f} %" if start else ""
        print(f"  {name:44}{number(start, digits):>10}{number(end, digits):>10}{change:>9}  {unit}")
    last = lines[-1]
    print(f"  posts opened {last['opened']}, never came back {last['stuck']}"
          + (", Low Power Mode was ON" if any(line["lowPower"] for line in lines) else ""))
    held = rising(lines)
    if len(lines) < 7:
        print("  too short to tell what is held (7 minutes at least)")
    elif held:
        print("  held and never let go:")
        for name, start, end in held:
            print(f"    {name}: {start} -> {end}")
    else:
        print("  no count grew")
    print()


def compare(runs):
    names = [header.get("label", "?") for header, _ in runs]
    print(f"At the end of the run: {names[0]} -> {names[1]}")
    for key, name, unit, higher, digits in MEASURES:
        pairs = [ends(lines, key) for _, lines in runs]
        if None in pairs:
            continue
        before, after = pairs[0][1], pairs[1][1]
        change = (after - before) / before * 100 if before else 100 if after else 0
        verdict = "" if abs(change) < 5 else "better" if (change > 0) == higher else "worse"
        print(f"  {name:44}{number(before, digits):>10}{number(after, digits):>10}{change:>+8.0f} %  {unit:6}{verdict}")


def reference(header, lines):
    def cell(key, digits):
        pair = ends(lines, key)
        return "-" if pair is None else f"{number(pair[0], digits)} / {number(pair[1], digits)}"

    row = [header.get("startedAt", "?")[:10], header.get("label", "?"), header.get("device", "?"), header.get("system", "?"),
           header.get("build", "?"), str(len(lines)), cell("movingFPS", 0), cell("movingWorst", 1), cell("mainThread", 0),
           cell("gpuMean", 2), cell("stillClipFPS", 0), cell("stillQuietFPS", 0), cell("stillCalmFPS", 0), cell("memory", 0),
           cell("thermal", 0), ", ".join(name for name, _, _ in rising(lines)) or "none"]
    print("| " + " | ".join(row) + " |")


# The curves -----------------------------------------------------------------

STYLE = """
.viz { color-scheme: light; --page: #f6f6f6; --surface: #ffffff; --ink: #191919; --muted: #666666; --grid: #e6e6e6;
  --series-1: #257de0; --series-2: #f47230; }
@media (prefers-color-scheme: dark) { .viz { color-scheme: dark; --page: #101010; --surface: #191919; --ink: #efefef;
  --muted: #9c9c9c; --grid: #2e2e2e; --series-1: #338ced; --series-2: #e76624; } }
body { margin: 0; } .viz { background: var(--page); color: var(--ink); padding: 24px; min-height: 100vh;
  box-sizing: border-box; font: 14px/1.4 system-ui, sans-serif; }
h1 { font-size: 20px; margin: 0 0 4px; } h2 { font-size: 16px; margin: 28px 0 8px; } p { color: var(--muted); margin: 0 0 12px; }
.legend { display: flex; gap: 20px; margin: 0 0 16px; } .legend span::before { content: ""; display: inline-block;
  width: 16px; height: 2px; margin-right: 8px; vertical-align: middle; background: var(--c); }
.panels { display: grid; grid-template-columns: repeat(auto-fill, minmax(300px, 1fr)); gap: 12px; }
figure { background: var(--surface); margin: 0; padding: 12px; border-radius: 8px; } figcaption { font-weight: 600; }
figcaption small { color: var(--muted); font-weight: 400; } svg { width: 100%; height: auto; display: block; }
svg text { fill: var(--muted); font-size: 11px; font-variant-numeric: tabular-nums; } .end { fill: var(--ink); font-weight: 600; }
.tip { min-height: 20px; color: var(--muted); font-variant-numeric: tabular-nums; }
.scroll { overflow-x: auto; background: var(--surface); border-radius: 8px; } table { border-collapse: collapse; }
td, th { padding: 4px 10px; text-align: right; white-space: nowrap; font-variant-numeric: tabular-nums;
  border-bottom: 1px solid var(--grid); } td:first-child, th:first-child { text-align: left; }
"""

SCRIPT = """
document.querySelectorAll('figure').forEach(figure => {
  const svg = figure.querySelector('svg'), hair = svg.querySelector('.hair'), tip = figure.querySelector('.tip');
  const points = JSON.parse(figure.dataset.points), rest = tip.textContent;
  const at = minute => {
    const point = points.find(p => p[0] === minute);
    if (!point) return;
    hair.setAttribute('x1', point[1]); hair.setAttribute('x2', point[1]); hair.style.display = '';
    tip.textContent = 'Minute ' + minute + ': ' + point[2];
  };
  svg.addEventListener('pointermove', event => {
    const box = svg.getBoundingClientRect(), x = (event.clientX - box.left) / box.width * 320;
    at(points.reduce((a, b) => Math.abs(b[1] - x) < Math.abs(a[1] - x) ? b : a)[0]);
  });
  svg.addEventListener('pointerleave', () => { hair.style.display = 'none'; tip.textContent = rest; });
});
"""


def ceiling(value):
    """The round number the axis ends on."""
    if value <= 0:
        return 1
    size = 10 ** (len(str(int(value))) - 1) if value >= 1 else 0.1
    for step in (1, 1.2, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10):
        if step * size >= value:
            return step * size
    return value


def panel(name, unit, digits, runs):
    """One measure, a line a run: `runs` holds each run's (minute, value)s."""
    left, right, top, bottom = 38, 276, 12, 120
    everything = [value for values in runs for _, value in values]
    if not everything:
        return ""
    high = ceiling(max(everything))
    last = max(minute for values in runs for minute, _ in values)

    def x(minute):
        return left + (minute - 1) / max(last - 1, 1) * (right - left)

    def y(value):
        return bottom - value / high * (bottom - top)

    marks = []
    for share in (0, 0.5, 1):
        level = y(high * share)
        marks.append(f'<line x1="{left}" x2="{right}" y1="{level:.1f}" y2="{level:.1f}" stroke="var(--grid)"/>')
        tick = f"{high * share:,.4g}" if high < 10_000 else f"{high * share / 1000:,.4g}K"
        marks.append(f'<text x="{left - 6}" y="{level + 4:.1f}" text-anchor="end">{tick}</text>')
    marks.append(f'<text x="{left}" y="{bottom + 16}">1</text>')
    marks.append(f'<text x="{right}" y="{bottom + 16}" text-anchor="end">{last} min</text>')
    marks.append(f'<line class="hair" y1="{top}" y2="{bottom}" stroke="var(--muted)" style="display:none"/>')
    labels = []
    for index, values in enumerate(runs):
        if not values:
            continue
        color = f"var(--series-{index + 1})"
        path = " ".join(f"{x(minute):.1f},{y(value):.1f}" for minute, value in values)
        marks.append(f'<polyline points="{path}" fill="none" stroke="{color}" stroke-width="2" '
                     'stroke-linejoin="round" stroke-linecap="round"/>')
        minute, value = values[-1]
        marks.append(f'<circle cx="{x(minute):.1f}" cy="{y(value):.1f}" r="4" fill="{color}" stroke="var(--surface)" stroke-width="2"/>')
        labels.append([y(value) + 4, number(value, digits)])
    # Two ends close together: their numbers are moved apart.
    if len(labels) == 2 and abs(labels[0][0] - labels[1][0]) < 13:
        labels.sort()
        middle = (labels[0][0] + labels[1][0]) / 2
        labels[0][0], labels[1][0] = middle - 7, middle + 7
    marks += [f'<text class="end" x="{right + 8}" y="{level:.1f}">{text}</text>' for level, text in labels]
    minutes = sorted({minute for values in runs for minute, _ in values})
    points = []
    for minute in minutes:
        found = [dict(values).get(minute) for values in runs]
        words = " / ".join("-" if value is None else number(value, digits) for value in found)
        points.append([minute, round(x(minute), 1), f"{words} {unit}".strip()])
    data = html.escape(json.dumps(points), quote=True)
    ends_text = " / ".join(f"{number(values[0][1], digits)} to {number(values[-1][1], digits)}" for values in runs if values)
    return (f'<figure data-points="{data}"><figcaption>{html.escape(name)} <small>{html.escape(unit)}</small></figcaption>'
            f'<svg viewBox="0 0 320 142" role="img" aria-label="{html.escape(name)}: {ends_text}">{"".join(marks)}</svg>'
            f'<div class="tip">{ends_text}</div></figure>')


def table(header, lines):
    keys = [(key, name, digits) for key, name, _, _, digits in MEASURES]
    heads = "".join(f"<th>{line['minute']}</th>" for line in lines)
    rows = []
    for key, name, digits in keys:
        cells = "".join(f"<td>{number(line[key], digits) if line.get(key, -1) >= 0 else '-'}</td>" for line in lines)
        rows.append(f"<tr><td>{html.escape(name)}</td>{cells}</tr>")
    for name in sorted({name for line in lines for name in line["counts"]}):
        cells = "".join(f"<td>{line['counts'].get(name, 0)}</td>" for line in lines)
        rows.append(f"<tr><td>{html.escape(name)}</td>{cells}</tr>")
    return (f"<h2>{html.escape(title(header))}</h2><div class='scroll'><table><tr><th>Minute</th>{heads}</tr>"
            f"{''.join(rows)}</table></div>")


def page(runs):
    panels = []
    for key, name, unit, _, digits in MEASURES:
        series = [[(line["minute"], line[key]) for line in lines if line.get(key, -1) >= 0] for _, lines in runs]
        panels.append(panel(name, unit, digits, series))
    held = sorted({name for _, lines in runs for name, _, _ in rising(lines)})
    counts = [panel(name, "", 0, [[(line["minute"], line["counts"].get(name, 0)) for line in lines] for _, lines in runs])
              for name in held]
    legend = "" if len(runs) == 1 else "<div class='legend'>" + "".join(
        f"<span style='--c:var(--series-{index + 1})'>{html.escape(title(header))}</span>"
        for index, (header, _) in enumerate(runs)) + "</div>"
    subtitle = title(runs[0][0]) if len(runs) == 1 else "The same minute played over and over: a flat line holds, a rising one does not."
    grew = f"<h2>Held and never let go</h2><div class='panels'>{''.join(counts)}</div>" if counts else (
        "<h2>No count grew</h2><p>Every object counted was back where it began.</p>")
    return ("<!DOCTYPE html><html lang='en'><meta charset='utf-8'><meta name='viewport' content='width=device-width'>"
            f"<title>Map endurance</title><style>{STYLE}</style><body><div class='viz'><h1>Map endurance</h1>"
            f"<p>{html.escape(subtitle)}</p>{legend}<div class='panels'>{''.join(panels)}</div>{grew}"
            f"{''.join(table(header, lines) for header, lines in runs)}</div><script>{SCRIPT}</script></body></html>")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("runs", nargs="+", metavar="RUN")
    parser.add_argument("--html", metavar="FILE")
    parser.add_argument("--reference", action="store_true")
    options = parser.parse_args()
    if len(options.runs) > 2:
        parser.error("one run, or two to compare")
    runs = [read(path) for path in options.runs]
    if options.reference:
        for header, lines in runs:
            reference(header, lines)
        return
    for header, lines in runs:
        report(header, lines)
    if len(runs) == 2:
        compare(runs)
    if options.html:
        with open(options.html, "w", encoding="utf-8") as file:
            file.write(page(runs))
        print(f"curves: {options.html}")


if __name__ == "__main__":
    main()
