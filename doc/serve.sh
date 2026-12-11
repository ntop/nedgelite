#!/bin/sh
#
# Serve the nEdge Lite User's Guide on a local web server, listening on
# every address (0.0.0.0), so it can be opened from another machine too.
#
#   ./serve.sh [port]          default port 4173, or $PORT
#   ./serve.sh --dev [port]    live reload while editing the pages
#
# The site is (re)built first when it is missing or older than its sources.
# Requires Node 18+ (npm install runs on the first use).
#
# Copyright (C) 2017-26 - ntop.org

set -e
cd "$(dirname "$0")"

DEV=0
[ "$1" = "--dev" ] && { DEV=1; shift; }
PORT=${1:-${PORT:-4173}}

command -v npm > /dev/null 2>&1 || { echo "npm not found: install Node.js 18+" >&2; exit 1; }
[ -d node_modules ] && [ node_modules -nt package.json ] || { npm install && touch node_modules; }

# Addresses to print (the server listens on all of them)
addrs() {
  echo "  http://localhost:$PORT/guides/nedgelite/"
  if command -v ip > /dev/null 2>&1; then
    ip -4 -o addr show scope global 2>/dev/null | awk -v p="$PORT" '{ split($4, a, "/"); print "  http://" a[1] ":" p "/guides/nedgelite/" }'
  fi
}

if [ $DEV = 1 ]; then
  echo "nEdge Lite User's Guide (live reload), listening on 0.0.0.0:$PORT:"; addrs
  exec ./node_modules/.bin/vitepress dev . --host 0.0.0.0 --port "$PORT"
fi

# Rebuild when dist is missing or a page/config is newer than it
if [ ! -f dist/index.html ] || [ -n "$(find . -path ./node_modules -prune -o -path ./dist -prune -o \
     -path ./.vitepress/cache -prune -o -type f -newer dist/index.html -print | head -1)" ]; then
  npm run build
fi

echo "nEdge Lite User's Guide, listening on 0.0.0.0:$PORT:"; addrs
exec ./node_modules/.bin/vitepress preview . --host 0.0.0.0 --port "$PORT"
