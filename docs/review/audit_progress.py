#!/usr/bin/env python3
# Stamp UI-AUDIT-PROGRESS.md onto UI-AUDIT.html: card classes, a status line per finding, a progress strip.
# Usage: python3 docs/review/audit_progress.py   (idempotent; run after editing the progress table)
import html, pathlib, re

here = pathlib.Path(__file__).resolve().parent
page = here / "UI-AUDIT.html"
rows = {}
for line in (here / "UI-AUDIT-PROGRESS.md").read_text().splitlines():
    m = re.match(r"\|\s*(F\d+)\s*\|\s*(\w+)\s*\|\s*([^|]*)\|\s*([^|]*)\|", line)
    if m:
        rows[m[1]] = (m[2], m[3].strip(), m[4].strip())

s = page.read_text()
CSS = """<style id="progress-css">
.card.st-done{opacity:.62}.card.st-done h3{text-decoration:line-through;text-decoration-thickness:2px}
.status{margin:.2em 0 .6em;font-size:14px;font-weight:600}
.status .pill{display:inline-block;padding:1px 8px;border-radius:99px;margin-right:6px;color:#fff}
.pill.done{background:#1e8e3e}.pill.partial{background:#b06000}.pill.doing{background:#1a73e8}
.pill.todo{background:#80868b}.pill.waiting{background:#a142f4}
#progress{border:1px solid color-mix(in srgb,currentColor 20%,transparent);border-radius:10px;padding:12px 16px;margin:16px 0}
#progress ol{columns:2;margin:.4em 0 0;padding-left:1.4em}#progress li.done{text-decoration:line-through;opacity:.7}
@media(max-width:600px){#progress ol{columns:1}}
</style>"""
s = re.sub(r'<style id="progress-css">.*?</style>', "", s, flags=re.S)
s = s.replace("</head>", CSS + "\n</head>", 1)

counts = {}
for f, (st, commit, note) in rows.items():
    counts[st] = counts.get(st, 0) + 1
    s = re.sub(rf'<div class="card[^"]*" id="{f}">', f'<div class="card st-{st}" id="{f}">', s)
    s = re.sub(rf'<p class="status" data-f="{f}">.*?</p>', "", s, flags=re.S)
    c = f" · <code>{html.escape(commit)}</code>" if commit else ""
    line = f'<p class="status" data-f="{f}"><span class="pill {st}">{st}</span>{html.escape(note)}{c}</p>'
    s = re.sub(rf'(<div class="card[^"]*" id="{f}"><h3>.*?</h3>)', lambda m: m[1] + line, s, count=1, flags=re.S)

items = "".join(
    f'<li class="{st}"><a href="#{f}">{f}</a> <span class="pill {st}">{st}</span> {html.escape(note)}</li>'
    for f, (st, _, note) in rows.items())
summary = " · ".join(f"{n} {k}" for k, n in sorted(counts.items()))
block = (f'<!--progress--><section id="progress"><h2>Progress</h2><p>{summary}. '
         f'Crossed out = done. Source: <code>docs/review/UI-AUDIT-PROGRESS.md</code>.</p><ol>{items}</ol></section><!--/progress-->')
s = re.sub(r"<!--progress-->.*?<!--/progress-->", "", s, flags=re.S)
s = s.replace('<h2 id="summary"', block + '\n<h2 id="summary"', 1) if 'id="summary"' in s else s
page.write_text(s)
print(summary)
