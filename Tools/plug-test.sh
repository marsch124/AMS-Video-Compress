#!/bin/bash
# plug-test.sh [moment ...]  — the pull-the-plug test (0.9, his pick 9 of 29 Dec 2026).
#
# "The app is ended at 10 moments (making, saving, removing, renaming) and restarted:
#  nothing lost, nothing twice, nothing left lying around."
#
# For each moment (they are listed in App/Sources/Plug.swift) the Mac app is started hidden on invented videos with
# `-die:<moment>`, ends itself there as a power cut would, and is started again without it. Then the disk is looked at.
# One line per moment: `PLUG <moment> ok` or `PLUG <moment> FAIL: <why>`; the last line counts. Exit code 1 when one failed.
#
# Nothing shows on the screen and nothing of the real app is touched:
#   - the app runs from a copy with its own name ("AMS Video Compress Plug") and its own settings, which are removed at the end;
#   - every moment has its own folder with its own videos, notes (`-inbox`), new files, second copies and temporary files;
#   - only the moment "removed" uses the Trash (that is what it tests): its invented videos are taken out of it again.
#
#   PLUG_SCRATCH=<folder>   where the test works (default: a folder in the temporary folder); emptied at the start
#   PLUG_APP=<…/AMS Video Compress.app>   an unsigned Debug build to test; without it the script builds one
#   PLUG_KEEP=1             keep the folders of the moments that passed too (those that failed are always kept)
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"
SCRATCH="${PLUG_SCRATCH:-${TMPDIR:-/tmp}/ams-plug-test}"
FFMPEG="$(command -v ffmpeg || echo /opt/homebrew/bin/ffmpeg)"
[ -x "$FFMPEG" ] || { echo "PLUG cannot run: ffmpeg is not installed"; exit 2; }
case "$SCRATCH" in */plug|*/ams-plug-test) ;; *) echo "PLUG cannot run: PLUG_SCRATCH must end in /plug or /ams-plug-test (it is emptied)"; exit 2;; esac
rm -rf "$SCRATCH"; mkdir -p "$SCRATCH/clips" || exit 2

# 1. The app: an unsigned build that is in none of the Mac's lists.
APP="${PLUG_APP:-}"
LS=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
if [ -z "$APP" ]; then
  DD="$SCRATCH/build"
  (cd "$REPO" && xcodegen generate >/dev/null 2>&1 && xcodebuild build -project AMSVideoCompress.xcodeproj -scheme AMSVideoCompress -destination 'platform=macOS' \
     -derivedDataPath "$DD" CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO 2>&1 | grep -E "error:|BUILD (SUCCEEDED|FAILED)" | sort -u | cut -c1-300)
  APP="$DD/Build/Products/Debug/AMS Video Compress.app"
  [ -d "$APP" ] && { for x in "$APP"/Contents/PlugIns/*.appex; do [ -e "$x" ] && pluginkit -r "$x" 2>/dev/null; done; "$LS" -u "$APP" 2>/dev/null; }
fi
[ -x "$APP/Contents/MacOS/AMSVideoCompress" ] || { echo "PLUG cannot run: there is no built app at $APP"; exit 2; }
# The test's own copy: another name for the running app and its own settings, no extensions.
COPY="$SCRATCH/app/AMS Video Compress Plug.app"; ID=com.schabbauer.AMSVideoCompress.plugtest
mkdir -p "$SCRATCH/app" && cp -R "$APP" "$COPY" && rm -rf "$COPY/Contents/PlugIns" && mv "$COPY/Contents/MacOS/AMSVideoCompress" "$COPY/Contents/MacOS/AMSVideoCompressPlug" || exit 2
PL="$COPY/Contents/Info.plist"
plutil -replace CFBundleExecutable -string AMSVideoCompressPlug "$PL" && plutil -replace CFBundleIdentifier -string "$ID" "$PL" \
  && plutil -replace CFBundleName -string "AMS Video Compress Plug" "$PL" && plutil -replace CFBundleDisplayName -string "AMS Video Compress Plug" "$PL" || exit 2
# (It offers the Mac nothing: no Finder command, no link, no kind of file to open.)
for k in NSServices CFBundleURLTypes CFBundleDocumentTypes; do plutil -remove $k "$PL" 2>/dev/null; done
defaults delete "$ID" >/dev/null 2>&1

# 2. Three invented videos: colour bars with a tone, HEVC, 1080p, 6, 5 and 4 seconds (the app lists the biggest first).
draw() { "$FFMPEG" -nostdin -v error -y -f lavfi -i "testsrc2=size=1920x1080:rate=30:duration=$2" -f lavfi -i "sine=frequency=$3:duration=$2" \
           -c:v hevc_videotoolbox -b:v 14M -tag:v hvc1 -pix_fmt yuv420p -c:a aac -b:a 128k -shortest "$SCRATCH/clips/$1.mov"; }
draw "Harbour morning" 6 440 && draw "Lighthouse walk" 5 550 && draw "Boat" 4 660 || { echo "PLUG cannot run: the invented videos could not be drawn"; exit 2; }

# 3. The moments.
python3 "$REPO/Tools/plug-test.py" "$SCRATCH" "$COPY/Contents/MacOS/AMSVideoCompressPlug" "$ID" "$@"; CODE=$?

# 4. Nothing stays behind: the test's settings and its place in the Mac's lists.
defaults delete "$ID" >/dev/null 2>&1; rm -f "$HOME/Library/Preferences/$ID.plist"
rm -rf "$(getconf DARWIN_USER_TEMP_DIR)$ID.savedState"
"$LS" -u "$COPY" 2>/dev/null
exit $CODE
