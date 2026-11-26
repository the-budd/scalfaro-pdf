"""
Converte lezioni Markdown (sintassi tipo Marp) in presentazioni HTML + PDF.

Uso:
  python build_presentation.py percorso/slides.md
  python build_presentation.py --scan percorso/ripasso
  python build_presentation.py percorso/lezione.md --from-lezione

Output (accanto al .md, cartella presentazione/):
  index.html          presentazione web (frecce / spazio)
  presentation.pdf    stesso layout, una pagina = una slide
  assets/scalfaro.css
  assets/deck.js
"""
from __future__ import annotations

import argparse
import html
import re
import shutil
import sys
from pathlib import Path

TOOL_DIR = Path(__file__).resolve().parent
THEME_DIR = TOOL_DIR / "theme"


def _require_markdown():
    try:
        import markdown
        from markdown.extensions.codehilite import CodeHiliteExtension
    except ImportError:
        print(
            "Manca il pacchetto 'markdown' (e Pygments per il codice).\n"
            "  pip install -r \"" + str(TOOL_DIR / "requirements.txt") + "\"",
            file=sys.stderr,
        )
        sys.exit(1)
    return markdown, CodeHiliteExtension


def parse_front_matter(text: str) -> tuple[dict[str, str], str]:
    text = text.replace("\r\n", "\n")
    meta: dict[str, str] = {}
    if not text.startswith("---"):
        return meta, text.lstrip("\n")
    rest = text[3:].lstrip("\n")
    end = rest.find("\n---")
    if end < 0:
        return meta, text
    block = rest[:end]
    body = rest[end + 4 :].lstrip("\n")
    for line in block.split("\n"):
        line = line.strip()
        if not line or line.startswith("#") or ":" not in line:
            continue
        key, val = line.split(":", 1)
        meta[key.strip().lower()] = val.strip().strip('"').strip("'")
    return meta, body


def split_slides(body: str, from_lezione: bool) -> list[str]:
    body = body.strip()
    if re.search(r"\n---\s*\n", "\n" + body + "\n"):
        parts = re.split(r"\n---\s*\n", body)
        return [p.strip() for p in parts if p.strip()]
    if from_lezione or re.search(r"(?m)^## ", body):
        chunks: list[str] = []
        current: list[str] = []
        for line in body.split("\n"):
            if line.startswith("## ") and current:
                chunks.append("\n".join(current).strip())
                current = [line]
            else:
                current.append(line)
        if current:
            chunks.append("\n".join(current).strip())
        return [c for c in chunks if c]
    return [body] if body else []


def _new_markdown(markdown_mod, CodeHiliteExtension):
    return markdown_mod.Markdown(
        extensions=[
            "extra",
            "sane_lists",
            "nl2br",
            CodeHiliteExtension(linenums=False, guess_lang=False, css_class="highlight"),
        ]
    )


def expand_columns(src: str, convert=None) -> str:
    """Sintassi:

    ::: columns
    ::: column
    sinistra
    :::
    ::: column
    destra
    :::
    :::
    """
    lines = src.split("\n")
    out: list[str] = []
    i = 0
    while i < len(lines):
        if lines[i].strip() == "::: columns":
            i += 1
            cols: list[str] = []
            current: list[str] | None = None
            while i < len(lines):
                s = lines[i].strip()
                if s == "::: column":
                    if current is not None:
                        cols.append("\n".join(current))
                    current = []
                    i += 1
                    continue
                if s == ":::":
                    if current is not None:
                        cols.append("\n".join(current))
                        current = None
                        i += 1
                        continue
                    i += 1
                    break
                if current is not None:
                    current.append(lines[i])
                i += 1
            html_cols = "".join(
                f'<div class="col">{convert(c.strip()) if convert else c.strip()}</div>\n'
                for c in cols
                if c.strip()
            )
            out.append(f'<div class="cols">\n{html_cols}</div>')
            continue
        out.append(lines[i])
        i += 1
    return "\n".join(out)


BOX_LABELS = {
    "ok": "In aula",
    "warn": "Attenzione",
    "later": "Non oggi",
}


def expand_boxes(src: str, convert=None) -> str:
    """Sintassi:

    ::: box warn
    testo
    :::
    """
    lines = src.split("\n")
    out: list[str] = []
    i = 0
    while i < len(lines):
        s = lines[i].strip()
        m = re.match(r"^::: box (ok|warn|later)$", s)
        if m:
            kind = m.group(1)
            label = BOX_LABELS[kind]
            i += 1
            body: list[str] = []
            while i < len(lines) and lines[i].strip() != ":::":
                body.append(lines[i])
                i += 1
            if i < len(lines):
                i += 1
            inner = "\n".join(body).strip()
            inner_html = convert(inner) if convert else inner
            out.append(
                f'<div class="callout {kind}">'
                f'<span class="label">{html.escape(label)}</span>'
                f"{inner_html}</div>"
            )
            continue
        out.append(lines[i])
        i += 1
    return "\n".join(out)


def extract_notes(src: str) -> tuple[str, str]:
    notes: list[str] = []

    def keep(m: re.Match) -> str:
        notes.append(m.group(1).strip())
        return ""

    body = re.sub(
        r"<!--\s*notes:\s*(.*?)-->",
        keep,
        src,
        flags=re.DOTALL | re.IGNORECASE,
    )
    return body, "\n".join(notes)


def md_to_html(src: str, markdown_mod, CodeHiliteExtension) -> str:
    src, notes = extract_notes(src)

    def convert(piece: str) -> str:
        return _new_markdown(markdown_mod, CodeHiliteExtension).convert(piece)

    src = expand_columns(src, convert)
    src = expand_boxes(src, convert)
    out = convert(src)
    if notes:
        out += f'<aside class="notes">{html.escape(notes)}</aside>'
    return out


def cover_html(meta: dict[str, str]) -> str:
    title = html.escape(meta.get("title", "Lezione"))
    code = html.escape(meta.get("code", ""))
    course = html.escape(meta.get("course", "TPSIT"))
    school = html.escape(meta.get("school", "I.I.S. E. Scalfaro"))
    subtitle = html.escape(meta.get("subtitle", ""))
    bits = [f'<p class="kicker">{school}</p>', f"<h1>{title}</h1>"]
    if code:
        bits.append(f'<p class="code-pill">{code}</p>')
    if course:
        bits.append(f'<p class="course">{course}</p>')
    if subtitle:
        bits.append(f'<p class="subtitle">{subtitle}</p>')
    return '<section class="slide cover" data-slide="0">' + "".join(bits) + "</section>"


def render_html(meta: dict[str, str], slides_html: list[str], css_rel: str, js_rel: str) -> str:
    title = html.escape(meta.get("title", "Presentazione"))
    code = html.escape(meta.get("code", ""))
    sections = []
    offset = 0
    if meta.get("title"):
        sections.append(cover_html(meta))
        offset = 1
    for i, body in enumerate(slides_html, start=offset):
        sections.append(f'<section class="slide" data-slide="{i}">{body}</section>')
    total = len(sections)
    footer_left = html.escape(meta.get("school", "I.I.S. E. Scalfaro"))
    footer_mid = html.escape(" · ".join(x for x in (code, meta.get("course", "")) if x))
    slides_joined = "\n".join(sections)
    return f"""<!DOCTYPE html>
<html lang="it">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>{title}</title>
  <link rel="stylesheet" href="{html.escape(css_rel)}">
</head>
<body>
  <div class="deck" data-total="{total}" id="deck">
{slides_joined}
  </div>
  <footer class="chrome">
    <span>{footer_left}</span>
    <span>{footer_mid}</span>
    <span class="counter"><span id="cur">1</span> / {total}</span>
  </footer>
  <script src="{html.escape(js_rel)}"></script>
</body>
</html>
"""


def pygments_css() -> str:
    try:
        from pygments.formatters import HtmlFormatter
        return HtmlFormatter(style="friendly").get_style_defs(".highlight")
    except Exception:
        return ""


def write_assets(out_dir: Path) -> tuple[str, str]:
    assets = out_dir / "assets"
    assets.mkdir(parents=True, exist_ok=True)
    css_src = THEME_DIR / "scalfaro.css"
    js_src = THEME_DIR / "deck.js"
    css_dst = assets / "scalfaro.css"
    extra = pygments_css()
    base = css_src.read_text(encoding="utf-8")
    css_dst.write_text(base + "\n" + extra, encoding="utf-8")
    shutil.copy2(js_src, assets / "deck.js")
    return "assets/scalfaro.css", "assets/deck.js"


def html_to_pdf(index_html: Path, pdf_path: Path) -> None:
    try:
        from playwright.sync_api import sync_playwright
    except ImportError:
        print(
            "HTML ok, PDF saltato: pip install playwright && playwright install chromium",
            file=sys.stderr,
        )
        return
    uri = index_html.resolve().as_uri() + "?print=1"
    try:
        with sync_playwright() as p:
            browser = p.chromium.launch()
            page = browser.new_page()
            page.goto(uri, wait_until="load")
            page.emulate_media(media="print")
            page.pdf(
                path=str(pdf_path),
                width="1920px",
                height="1080px",
                print_background=True,
                prefer_css_page_size=True,
            )
            browser.close()
    except Exception as err:
        print(
            "HTML ok, PDF saltato (Chromium Playwright assente o errore): "
            + str(err).split("\n")[0]
            + " — eseguire: playwright install chromium",
            file=sys.stderr,
        )
        return
    print("  PDF:", pdf_path)


def build_one(md_path: Path, from_lezione: bool, out_dir: Path | None) -> Path:
    markdown_mod, CodeHiliteExtension = _require_markdown()
    text = md_path.read_text(encoding="utf-8")
    meta, body = parse_front_matter(text)
    if "title" not in meta:
        m = re.search(r"(?m)^#\s+(.+)$", body)
        if m:
            meta["title"] = m.group(1).strip()
    if "code" not in meta:
        meta["code"] = md_path.parent.name.split("_")[0]
    slides_md = split_slides(body, from_lezione=from_lezione)
    if not slides_html_guard(slides_md):
        raise SystemExit(f"Nessuna slide in {md_path}")
    slides_html = [md_to_html(s, markdown_mod, CodeHiliteExtension) for s in slides_md]
    dest = out_dir or (md_path.parent / "presentazione")
    dest.mkdir(parents=True, exist_ok=True)
    css_rel, js_rel = write_assets(dest)
    index = dest / "index.html"
    index.write_text(render_html(meta, slides_html, css_rel, js_rel), encoding="utf-8")
    print("  HTML:", index)
    html_to_pdf(index, dest / "presentation.pdf")
    return dest


def slides_html_guard(slides_md: list[str]) -> bool:
    return bool(slides_md)


def find_sources(root: Path) -> list[tuple[Path, bool]]:
    found: list[tuple[Path, bool]] = []
    for d in sorted(p for p in root.rglob("*") if p.is_dir()):
        if d.name in {"presentazione", "assets", "theme"}:
            continue
        slides = d / "slides.md"
        lezione = d / "lezione.md"
        if slides.is_file():
            found.append((slides, False))
        elif lezione.is_file():
            found.append((lezione, True))
    return found


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Markdown → HTML + PDF (slide didattiche Scalfaro)")
    parser.add_argument("path", nargs="?", help="File .md oppure cartella con --scan")
    parser.add_argument("--scan", metavar="DIR", help="Trova slides.md (o lezione.md) ricorsivamente")
    parser.add_argument("--from-lezione", action="store_true", help="Spezza sulle ## anche senza ---")
    parser.add_argument("--out", metavar="DIR", help="Cartella di output (default: <lezione>/presentazione)")
    args = parser.parse_args(argv)
    if hasattr(sys.stdout, "reconfigure"):
        try:
            sys.stdout.reconfigure(errors="replace")
        except Exception:
            pass

    jobs: list[tuple[Path, bool]] = []
    if args.scan:
        root = Path(args.scan)
        if not root.is_dir():
            print("Cartella inesistente:", root, file=sys.stderr)
            return 1
        jobs = find_sources(root)
        if not jobs:
            print("Nessun slides.md / lezione.md in", root, file=sys.stderr)
            return 1
    elif args.path:
        p = Path(args.path)
        if p.is_dir():
            jobs = find_sources(p)
        elif p.is_file():
            jobs = [(p, args.from_lezione)]
        else:
            print("Percorso inesistente:", p, file=sys.stderr)
            return 1
    else:
        parser.print_help()
        return 1

    out_root = Path(args.out) if args.out else None
    for md_path, from_lez in jobs:
        print("->", md_path)
        dest = None
        if out_root:
            dest = out_root / md_path.parent.name
        build_one(md_path, from_lezione=from_lez or args.from_lezione, out_dir=dest)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
