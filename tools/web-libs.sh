#!/bin/sh
# The chat panel's three libraries (marked 12.0.2, DOMPurify 3.1.6, MathJax 3.2.2 tex-svg-full), fetched at these
# versions into app/Margin/Web/lib and checked against tools/web-libs.sha256. Not in git: MathJax's font data matches
# deny-list patterns by chance, as base64 does (AGENTS.md). xcodegen runs this first (preGenCommand in project.yml).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$here/../app/Margin/Web/lib" && cd "$here/../app/Margin/Web/lib"
get() { [ -f "$1" ] || curl -sSfL -o "$1" "$2"; }
get marked.min.js https://cdn.jsdelivr.net/npm/marked@12.0.2/marked.min.js
get purify.min.js https://cdn.jsdelivr.net/npm/dompurify@3.1.6/dist/purify.min.js
get tex-svg-full.js https://cdn.jsdelivr.net/npm/mathjax@3.2.2/es5/tex-svg-full.js
shasum -a 256 -c --quiet "$here/web-libs.sha256" || { echo "web-libs: a file differs from its pinned hash; delete app/Margin/Web/lib and rerun" >&2; exit 1; }
