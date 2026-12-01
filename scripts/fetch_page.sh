#!/usr/bin/env bash
# Render a job posting with headless Chrome (handles JavaScript-only job boards) and print its
# visible text. Use when WebFetch returns an empty shell, a cookie wall or too little text.
# Usage: scripts/fetch_page.sh <url> [max-chars, default 60000]
set -euo pipefail
url="${1:?usage: fetch_page.sh <url> [max-chars]}"; max="${2:-60000}"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
google-chrome --headless=new --disable-gpu --no-first-run --user-data-dir="$tmp/profile" \
  --virtual-time-budget=15000 --timeout=45000 --dump-dom "$url" 2>/dev/null > "$tmp/page.html" || true
python3 -I - "$tmp/page.html" "$max" <<'PY'
import html, re, sys
raw = open(sys.argv[1], encoding="utf-8", errors="replace").read()
# Salary figures that job boards keep in the page data and only show after a click or login
# (StepStone "Gehalt anzeigen": {"isPredicted":true,"min":58000,"max":79000,"period":"Jahr"}; JSON-LD
# baseSalary). They vanish with the <script> tags below, so pull them out first (2026-12-01: the
# Researcher estimated 80-105k for a posting whose page carried 58-79k).
salary = []
data = html.unescape(raw)
for m in re.finditer(r'[Ss]alary"\s*:\s*\{(?:"salary"\s*:\s*\{)?[^{}]{0,400}', data):
    blob = m.group(0)
    lo, hi = (re.search(r'"(?:%s)"\s*:\s*"?(\d{4,7})' % k, blob) for k in ("min|minValue", "max|maxValue"))
    if lo and hi:
        per = re.search(r'"(?:period|unitText)"\s*:\s*"([^"]+)"', blob)
        kind = "predicted by the job board" if re.search(r'"isPredicted"\s*:\s*true', blob) else "stated in the page data"
        line = f"{int(lo.group(1)):,}-{int(hi.group(1)):,} EUR per {per.group(1) if per else 'year?'} ({kind})"
        if line not in salary:
            salary.append(line)
raw = re.sub(r"(?is)<(script|style|noscript|svg|head)[^>]*>.*?</\1>", " ", raw)
raw = re.sub(r"(?i)<br\s*/?>|</(p|div|li|h[1-6]|tr|section)>", "\n", raw)
text = html.unescape(re.sub(r"<[^>]+>", " ", raw))
lines = [re.sub(r"[ \t ]+", " ", l).strip() for l in text.splitlines()]
out = "\n".join(l for l in lines if l)
if out and salary:
    out = "SALARY ON PAGE (from the page data, not in the visible text): " + "; ".join(salary) + "\n" + out
print(out[: int(sys.argv[2])] if out else "FETCH_FAILED: page rendered no text (login wall or bot block?)")
PY
