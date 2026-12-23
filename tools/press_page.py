#!/usr/bin/env python3
"""Build and check an app's press page.

    python3 tools/press_page.py            write press/index.html
    python3 tools/press_page.py --check    say what is wrong, change nothing

press/_press.json holds facts, each with the file or public record it came
from. press/_owner.md holds the owner's words, which only the owner writes.
An empty slot leaves a comment in the page and nothing a visitor can see.
docs/templates/press/README.md says how to fill both.
"""
from __future__ import annotations

import argparse
import datetime as dt
import html
import json
import re
import subprocess
import sys
from pathlib import Path

SLOTS = ("one-line", "paragraph", "who-for", "quote", "announcement")
HEADINGS = {"who-for": "Who it is for", "quote": "From the maker", "announcement": "News"}
ENTRY = re.compile(r"^\*\*Owner, (\d{4}-\d{2}-\d{2}):\*\*\s*(.*)$")
EMAIL = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")
COLORS = ("bg", "ink", "muted", "rule", "accent")


class Problem(Exception):
    pass


def owner_words(text: str) -> dict[str, list[tuple[str, str]]]:
    """Slot name -> [(date, words)]. Words with no dated owner line are refused."""
    text = re.sub(r"<!--.*?-->", "", text, flags=re.S)
    text = re.sub(r"\A---\n.*?\n---\n", "", text, flags=re.S)
    out: dict[str, list[tuple[str, list[str]]]] = {s: [] for s in SLOTS}
    slot = None
    for line in text.splitlines():
        head = re.match(r"^##\s+(\S+)\s*$", line)
        if head:
            slot = head.group(1)
            if slot not in out:
                raise Problem(f"_owner.md: no slot is named '{slot}'")
            continue
        if slot is None or not line.strip():
            if slot and out[slot]:
                out[slot][-1][1].append("")
            continue
        entry = ENTRY.match(line.strip())
        if entry:
            try:
                dt.date.fromisoformat(entry.group(1))
            except ValueError:
                raise Problem(f"_owner.md: {slot}: '{entry.group(1)}' is not a date")
            out[slot].append((entry.group(1), [entry.group(2)]))
        elif out[slot]:
            out[slot][-1][1].append(line.strip())
        else:
            raise Problem(f"_owner.md: {slot} holds text with no dated owner entry")
    return {s: [(d, w) for d, lines in v if (w := "\n".join(lines).strip())] for s, v in out.items()}


def esc(s: str) -> str:
    return html.escape(s, quote=True)


def slot(name: str, words: dict) -> str:
    """The newest dated entry, or a comment that no visitor sees."""
    if not words[name]:
        return f"<!-- owner-slot:{name} empty -->"
    _, text = max(words[name])
    paras = "".join(f"<p>{esc(' '.join(p.split()))}</p>" for p in text.split("\n\n") if p.strip())
    head = f"<h2>{HEADINGS[name]}</h2>" if name in HEADINGS else ""
    tag = "blockquote" if name == "quote" else "div"
    return (f"<!-- owner-slot:{name} filled -->\n<section class=\"owner owner-{name}\">"
            f"{head}<{tag}>{paras}</{tag}></section>")


def variables(colors: dict) -> str:
    return "".join(f"--{k}:{colors[k]};" for k in COLORS)


def render(data: dict, words: dict, skeleton: str) -> str:
    theme = data["theme"]
    css = f":root{{color-scheme:{'light dark' if 'dark' in theme and 'light' in theme else 'dark' if 'dark' in theme else 'light'};" \
          f"{variables(theme.get('light') or theme['dark'])}" \
          f"--display:{theme['display']};--body:{theme['body']};" \
          f"--frame:{theme.get('frame', '1px solid var(--rule)')};--radius:{theme.get('radius', '10px')};" \
          f"--shadow:{theme.get('shadow', 'none')}}}"
    if "light" in theme and "dark" in theme:
        css += f"\n@media (prefers-color-scheme:dark){{:root{{{variables(theme['dark'])}}}}}"
    sheets = "".join(f'<link rel="stylesheet" href="{esc(u)}">\n' for u in theme.get("stylesheets", []))
    links = "".join(f'<li><a href="{esc(l["url"])}">{esc(l["label"])}</a></li>' for l in data.get("links", []))
    about = ""
    for block in data.get("about", []):
        about += f"<h3>{esc(block['heading'])}</h3>" if block.get("heading") else ""
        if "items" in block:
            about += "<ul>" + "".join(f"<li>{esc(i)}</li>" for i in block["items"]) + "</ul>"
        else:
            about += f"<p>{esc(block['text'])}</p>"
    facts = ""
    for f in data["facts"]:
        value = esc(f["value"])
        if f.get("url"):
            value = f'<a href="{esc(f["url"])}">{value}</a>'
        facts += f"<div><dt>{esc(f['label'])}</dt><dd>{value}</dd></div>\n"
    shots = "".join(
        f'<li><a href="{esc(s["src"])}"><img src="{esc(s["src"])}" alt="{esc(s["alt"])}" loading="lazy"></a></li>\n'
        for s in data.get("screenshots", []))
    if shots:
        shots = (f'<section class="shots"><h2>Screenshots</h2>\n<ul class="{esc(data.get("shot_shape", "tall"))}">\n'
                 f"{shots}</ul></section>")
    icon = data["icon"]
    fill = {
        "title": esc(f"{data['name']}: press"), "name": esc(data["name"]), "line": esc(data["line"]),
        "description": esc(data["line"]), "icon": esc(icon), "style": css, "sheets": sheets, "links": links,
        "home": esc(data["home"]), "about": about, "about_from": esc(data["about_from"]), "facts": facts,
        "screenshots": shots, **{f"slot:{s}": slot(s, words) for s in SLOTS},
    }
    return re.sub(r"\{\{([a-z:_-]+)\}\}", lambda m: fill[m.group(1)], skeleton)


def load(press: Path, root: Path) -> tuple[dict, str]:
    data = json.loads((press / "_press.json").read_text(encoding="utf-8"))
    words = owner_words((press / "_owner.md").read_text(encoding="utf-8"))
    skeleton = (root / "docs/templates/press/page.html").read_text(encoding="utf-8")
    return data, render(data, words, skeleton)


def luminance(color: str) -> float:
    channels = [int(color[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    r, g, b = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in channels]
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a: str, b: str) -> float:
    hi, lo = sorted((luminance(a), luminance(b)), reverse=True)
    return (hi + 0.05) / (lo + 0.05)


def site_emails(press: Path, root: Path) -> set[str]:
    """Addresses the site's other pages already show (the example: the pages beside it)."""
    if press.parent == root:
        listed = subprocess.run(["git", "-C", str(root), "ls-files", "-z", "--", "*.html"],
                                capture_output=True, text=True, timeout=60, check=True).stdout.split("\0")
        pages = [root / p for p in listed if p and not p.startswith(("docs/", "press/", "tools/"))]
    else:
        pages = [p for p in press.glob("*.html") if p.name != "index.html"]
    return {e.lower() for p in pages if p.is_file()
            for e in EMAIL.findall(p.read_text(encoding="utf-8", errors="ignore"))}


def sourced(data: dict):
    """Every claim on the page with the source it must have."""
    yield f"line '{data['line']}'", data.get("line_source")
    for f in data["facts"]:
        yield f"fact '{f['label']}'", f.get("source")
    for link in data.get("links", []):
        yield f"link '{link['label']}'", link.get("source")
    for i, block in enumerate(data.get("about", []), 1):
        yield f"about block {i}", block.get("source")


def check(press: Path, root: Path) -> list[str]:
    try:
        data, page = load(press, root)
    except (Problem, KeyError, OSError, ValueError) as error:
        return [str(error)]
    problems = []
    flat = lambda s: " ".join(s.split())
    for what, source in sourced(data):
        if not source:
            problems.append(f"{what}: names no source")
        elif "url" in source:
            continue
        elif not (root / source["file"]).is_file():
            problems.append(f"{what}: {source['file']} is not in the repository")
        else:
            says = source["says"] if isinstance(source["says"], list) else [source["says"]]
            text = flat((root / source["file"]).read_text(encoding="utf-8", errors="ignore"))
            problems += [f"{what}: {source['file']} no longer says '{s}'" for s in says if flat(s) not in text]
    for src in [data["icon"]] + [s["src"] for s in data.get("screenshots", [])]:
        if not (press / src).resolve().is_file():
            problems.append(f"{src}: no such picture")
    known = site_emails(press, root)
    problems += [f"{e}: an address no other page of the site shows"
                 for e in sorted({e.lower() for e in EMAIL.findall(page)} - known)]
    for mode in ("light", "dark"):
        colors = data["theme"].get(mode)
        for name in ("ink", "muted", "accent") if colors else ():
            ratio = contrast(colors[name], colors["bg"])
            if ratio < 4.5:
                problems.append(f"{mode} {name} on bg reads at {ratio:.1f} to 1; text needs 4.5")
    built = press / "index.html"
    if not built.is_file():
        problems.append("press/index.html has not been built")
    elif built.read_text(encoding="utf-8") != page:
        problems.append("press/index.html is not what _press.json and _owner.md build; run tools/press_page.py")
    return problems


def empty_slots(page: str) -> list[str]:
    return re.findall(r"<!-- owner-slot:([a-z-]+) empty -->", page)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("press", nargs="?", default="press")
    ap.add_argument("--check", action="store_true")
    args = ap.parse_args()
    root = Path(__file__).resolve().parent.parent
    press = (root / args.press).resolve()
    try:
        _, page = load(press, root)
    except (Problem, KeyError, OSError, ValueError) as error:
        print(f"press: {error}", file=sys.stderr)
        return 1
    if not args.check:
        (press / "index.html").write_text(page, encoding="utf-8")
    problems = check(press, root)
    for p in problems:
        print(f"press: {p}", file=sys.stderr)
    print(f"press: empty owner slots: {', '.join(empty_slots(page)) or 'none'}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
