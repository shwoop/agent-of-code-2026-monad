#!/usr/bin/env bash
# Fetch the day's puzzle statement at run time, so the issue does not have to contain it.
#
# Why this exists: Advent of Code asks that you do not publish puzzle text. If the statement only
# ever exists as a downloaded file in $WORK, a public repository can hold the code and the answers
# (encrypted) without republishing anybody's puzzle.
#
# usage: fetch-puzzle.sh DAY OUT
# env:   AOC_SESSION (required), AOC_YEAR (default 2026)
#
# Exits 2 when the statement cannot be fetched, because unlike the real input there is no sensible
# degraded mode: without a statement there is no task.
set -euo pipefail

day="${1:-}"
out="${2:-}"
case "$day" in
  ''|*[!0-9]*) printf 'usage: fetch-puzzle.sh DAY OUT\n' >&2; exit 2 ;;
esac
[ -n "$out" ] || { printf 'fetch-puzzle: OUT is required\n' >&2; exit 2; }

if [ -s "$out" ]; then
  printf 'cached   %s\n' "$out"
  exit 0
fi

if [ -z "${AOC_SESSION:-}" ]; then
  printf 'fetch-puzzle: AOC_SESSION is not set, so the statement cannot be fetched.\n' >&2
  printf 'fetch-puzzle: paste the statement into the issue instead.\n' >&2
  exit 2
fi

mkdir -p "$(dirname "$out")"

# The page is HTML; there is no HTML parser in the toolkit, so a small stdlib-only Python step does
# the fetching and the extraction. It is deliberately dumb: keep paragraphs, headings and code
# blocks, drop everything else.
python3 - "$day" "$out" <<'PY'
import html
import os
import re
import sys
import urllib.error
import urllib.request

day, out = sys.argv[1], sys.argv[2]
year = os.environ.get("AOC_YEAR", "2026")
session = os.environ.get("AOC_SESSION", "")
# AOC_PUZZLE_URL_BASE exists so the extraction can be tested offline against a
# saved page, and so a mirror can be used if adventofcode.com is unreachable.
base = os.environ.get("AOC_PUZZLE_URL_BASE", f"https://adventofcode.com/{year}")
url = f"{base}/day/{int(day)}"

request = urllib.request.Request(
    url,
    headers={
        "Cookie": f"session={session}",
        "User-Agent": "aoc2026-agent (personal use)",
    },
)
try:
    raw = urllib.request.urlopen(request, timeout=30).read().decode("utf-8", "replace")
except (urllib.error.HTTPError, urllib.error.URLError) as error:
    sys.exit(f"fetch-puzzle: cannot read {url}: {error}")

# Part two is appended as a second <article> once the puzzle is unlocked, so keep them all.
articles = re.findall(r"<article[^>]*>(.*?)</article>", raw, re.S | re.I)
if not articles:
    sys.exit(
        "fetch-puzzle: no <article> in the response -- usually a stale AOC_SESSION "
        "(the login page is served with HTTP 200)."
    )

text = "\n\n".join(articles)
text = re.sub(r"<pre><code[^>]*>", "\n```\n", text, flags=re.I)
text = re.sub(r"</code></pre>", "\n```\n", text, flags=re.I)
text = re.sub(r"<h2[^>]*>", "\n## ", text, flags=re.I)
text = re.sub(r"</h2>", "\n", text, flags=re.I)
text = re.sub(r"<h3[^>]*>", "\n### ", text, flags=re.I)
text = re.sub(r"</h3>", "\n", text, flags=re.I)
text = re.sub(r"<li[^>]*>", "\n- ", text, flags=re.I)
text = re.sub(r"<p[^>]*>", "\n\n", text, flags=re.I)
text = re.sub(r"<br\s*/?>", "\n", text, flags=re.I)
text = re.sub(r"<[^>]+>", "", text)
text = html.unescape(text)
text = re.sub(r"[ \t]+", " ", text)
text = re.sub(r"\n{3,}", "\n\n", text).strip()

if "--- Day" not in text:
    sys.exit("fetch-puzzle: the page has no day heading; refusing to write a partial statement")

with open(out, "w", encoding="utf-8") as handle:
    handle.write(text + "\n")
PY

printf 'fetched  %s (%s lines)\n' "$out" "$(wc -l <"$out" | tr -d ' ')"
