#!/bin/bash
# Quiet pictures of the Mac app, off the screen:  Tools/mac-pictures.sh <built .app> <videos folder> <out> name|args ...
APP="$1"; DEMO="$2"; OUT="$3"; shift 3; mkdir -p "$OUT"; HERE="$(cd "$(dirname "$0")" && pwd)"
W="${TMPDIR:-/tmp}/AMSVideoCompress-winid"; [ -x "$W" ] || swiftc -O "$HERE/winid.swift" -o "$W"
shot() { n="${1%%|*}"; a="${1#*|}"
  "$APP/Contents/MacOS/AMSVideoCompress" -ApplePersistenceIgnoreState YES -quiet "-demo:$DEMO" $a >"$OUT/$n.log" 2>&1 & P=$!
  sleep ${WAIT:-9}; i=0; for id in $("$W" $P | cut -d' ' -f1); do i=$((i+1)); screencapture -x -o -l"$id" "$OUT/$n-$i.png"; done
  [ $i -gt 0 ] || echo "no window: $n"; kill $P 2>/dev/null; wait $P 2>/dev/null; }
for s in "$@"; do shot "$s" & sleep 0.5; done; wait; ls "$OUT"
