#!/usr/bin/env bash
# The project's page: landing/, as it is.
#   tools/site.sh DIR   build it into DIR, to look at: python3 -m http.server -d DIR
#   PAGES_PROJECT=<name> tools/site.sh --deploy   build it and deploy it to that Cloudflare Pages project. Needs npx, and
#                       CLOUDFLARE_API_TOKEN (Pages Edit) and CLOUDFLARE_ACCOUNT_ID in the environment.
# Links to this repository come from the git remote at build time (__REPO__).
set -euo pipefail
case "${1:-}" in
  --deploy) : "${PAGES_PROJECT:?name the Pages project}"; t=$(mktemp -d); trap 'rm -rf "$t"' EXIT; out=$t/dist; mkdir "$out" ;;
  ""|-*) echo "usage: tools/site.sh DIR | --deploy" >&2; exit 2 ;;
  *) mkdir -p "$1"; out=$(cd "$1" && pwd) ;;
esac
cd "$(dirname "$0")/.."
repo=$(git remote get-url origin | sed -E 's#://[^@/]*@#://#; s#^git@([^:]+):#https://\1/#; s#\.git$##')  # never a credential
cp -r landing/. "$out/"
sed "s#__REPO__#$repo#g" landing/index.html > "$out/index.html"
if [ "$1" = --deploy ]; then
  cd "$t"
  npx --yes wrangler pages deploy dist --project-name "$PAGES_PROJECT" --branch main --commit-dirty=true
else
  echo "built $out"
fi
