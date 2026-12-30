#!/bin/sh
# The chat panel's libraries (marked 12.0.2, DOMPurify 3.1.6, MathJax 3.2.2 tex-svg-full, Mermaid 12.4.1, Vega 6.4.6,
# Vega-Lite 6.5.0), fetched at these versions into app/Margin/Web/lib and checked against tools/web-libs.sha256. Not in git: MathJax's font data matches
# deny-list patterns by chance, as base64 does (AGENTS.md). xcodegen runs this first (preGenCommand in project.yml).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$here/../app/Margin/Web/lib" && cd "$here/../app/Margin/Web/lib"
get() { [ -f "$1" ] || curl -sSfL -o "$1" "$2"; }
get marked.min.js https://cdn.jsdelivr.net/npm/marked@12.0.2/marked.min.js
get purify.min.js https://cdn.jsdelivr.net/npm/dompurify@3.1.6/dist/purify.min.js
get tex-svg-full.js https://cdn.jsdelivr.net/npm/mathjax@3.2.2/es5/tex-svg-full.js
get mermaid.min.js https://cdn.jsdelivr.net/npm/mermaid@12.4.1/dist/mermaid.min.js
get vega.min.js https://cdn.jsdelivr.net/npm/vega@6.4.6/build/vega.min.js
get vega-lite.min.js https://cdn.jsdelivr.net/npm/vega-lite@6.5.0/build/vega-lite.min.js
shasum -a 256 -c --quiet "$here/web-libs.sha256" || { echo "web-libs: a file differs from its pinned hash; delete app/Margin/Web/lib and rerun" >&2; exit 1; }
