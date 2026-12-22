#!/bin/sh
# ci_pre_xcodebuild.sh — AI Tech Update pre-build guard for Xcode Cloud.
#
# Xcode Cloud runs this script before every build. If any check fails, the
# script exits non-zero and the build stops immediately — so a problem that
# would otherwise only surface as an App Store Connect rejection email
# (after a full archive + upload) is caught in the first seconds instead.
#
# Design notes:
#   * Plain /bin/sh, no bash-isms — it runs on Apple's build machines.
#   * It does NOT stop at the first problem. Every check runs, every
#     failure is printed, and the script exits 1 at the end if anything
#     failed. One run gives the full list of what is wrong.
#   * Read-only: the script never modifies the checkout.

# Deliberately NOT `set -e`: we want all checks to run even when one fails.
# `set -u` is also left off so an unset CI variable can't kill the run
# before the checks report.

FAILURES=""

fail() {
    # Record and print one failure. $1 = short check name, $2 = detail.
    echo "FAIL [$1] $2"
    FAILURES="${FAILURES}
  - [$1] $2"
}

pass() {
    echo "OK   [$1] $2"
}

# ---------------------------------------------------------------------------
# Find the repository root.
#
# Xcode Cloud sets $CI_PRIMARY_REPOSITORY_PATH to the checkout. When the
# script is run by hand (or from another CI), fall back to locating the
# checkout relative to this script: it lives in <repo>/ci_scripts/, but we
# probe a few depths in case the layout ever moves. Last resort: the
# current directory. A candidate only counts if it actually contains the
# Xcode project.
# ---------------------------------------------------------------------------

looks_like_repo_root() {
    [ -f "$1/AITechUpdate/AITechUpdate.xcodeproj/project.pbxproj" ]
}

REPO_ROOT=""

if [ -n "${CI_PRIMARY_REPOSITORY_PATH:-}" ] && looks_like_repo_root "$CI_PRIMARY_REPOSITORY_PATH"; then
    REPO_ROOT="$CI_PRIMARY_REPOSITORY_PATH"
else
    SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
    for CANDIDATE in "$SCRIPT_DIR/.." "$SCRIPT_DIR/../.." "$SCRIPT_DIR/../../.." "$PWD"; do
        if looks_like_repo_root "$CANDIDATE"; then
            REPO_ROOT=$(CDPATH= cd -- "$CANDIDATE" && pwd)
            break
        fi
    done
fi

if [ -z "$REPO_ROOT" ]; then
    echo "FAIL [setup] Could not locate the repository root (no AITechUpdate/AITechUpdate.xcodeproj/project.pbxproj found)."
    exit 1
fi

echo "ci_pre_xcodebuild: checking $REPO_ROOT"

PBXPROJ="$REPO_ROOT/AITechUpdate/AITechUpdate.xcodeproj/project.pbxproj"
WATCH_ICONSET="$REPO_ROOT/AITechUpdate/AITechUpdateWatch/Assets.xcassets/AppIcon.appiconset"
WATCH_CONTENTS="$WATCH_ICONSET/Contents.json"

# ---------------------------------------------------------------------------
# Check 1 — Watch app icon index (the ITMS-90719 guard).
#
# History: the 1024x1024 entry in the Watch AppIcon.appiconset was declared
# as { idiom: "watch", role: "watch-marketing" }. The asset compiler does
# not accept "watch-marketing" as a role — the build log said
#   Unknown role value "watch-marketing"
# and silently dropped the icon, so every upload was rejected with
# ITMS-90719 (missing 1024 watchOS app icon) even though the PNG itself was
# perfect. The correct declaration is idiom "watch-marketing" with NO role.
#
# This check parses the JSON with python3 and verifies:
#   a) the 1024x1024 entry has idiom "watch-marketing" and no "role" key;
#   b) every filename referenced in the index exists in the folder;
#   c) icon-1024.png really is 1024x1024 (read from the PNG header).
# ---------------------------------------------------------------------------

CHECK="watch-icon"
if [ ! -f "$WATCH_CONTENTS" ]; then
    fail "$CHECK" "Watch icon index not found: $WATCH_CONTENTS"
else
    # python3 prints one "PROBLEM: ..." line per issue found, nothing if clean.
    ICON_PROBLEMS=$(python3 - "$WATCH_CONTENTS" "$WATCH_ICONSET" <<'PYEOF'
import json, os, struct, sys

contents_path, iconset_dir = sys.argv[1], sys.argv[2]

try:
    with open(contents_path) as f:
        data = json.load(f)
except Exception as e:
    print("PROBLEM: Contents.json is not valid JSON: %s" % e)
    sys.exit(0)

images = data.get("images", [])

# (a) The 1024 marketing entry must use the watch-marketing idiom, no role.
marketing = [i for i in images if i.get("size") == "1024x1024"]
if not marketing:
    print("PROBLEM: no 1024x1024 entry in the Watch icon index")
for entry in marketing:
    if entry.get("idiom") != "watch-marketing":
        print('PROBLEM: 1024x1024 entry has idiom "%s" — it must be "watch-marketing" '
              '(idiom "watch" + a role is silently dropped by the asset compiler; '
              'this caused ITMS-90719)' % entry.get("idiom"))
    if "role" in entry:
        print('PROBLEM: 1024x1024 entry has role "%s" — the marketing entry must '
              'have NO role key (the compiler rejects role "watch-marketing")'
              % entry.get("role"))

# (b) Every referenced file must exist.
for entry in images:
    name = entry.get("filename")
    if name and not os.path.isfile(os.path.join(iconset_dir, name)):
        print("PROBLEM: icon file referenced in Contents.json is missing: %s" % name)

# (c) The 1024 PNG must really be 1024x1024 (IHDR is at bytes 16..24).
png_path = os.path.join(iconset_dir, "icon-1024.png")
if os.path.isfile(png_path):
    with open(png_path, "rb") as f:
        header = f.read(24)
    if len(header) < 24 or header[:8] != b"\x89PNG\r\n\x1a\n":
        print("PROBLEM: icon-1024.png is not a PNG file")
    else:
        width, height = struct.unpack(">II", header[16:24])
        if (width, height) != (1024, 1024):
            print("PROBLEM: icon-1024.png is %dx%d — it must be exactly 1024x1024"
                  % (width, height))
PYEOF
)
    if [ -n "$ICON_PROBLEMS" ]; then
        echo "$ICON_PROBLEMS" | sed 's/^PROBLEM: /FAIL [watch-icon] /'
        FAILURES="${FAILURES}
$(echo "$ICON_PROBLEMS" | sed 's/^PROBLEM: /  - [watch-icon] /')"
    else
        pass "$CHECK" "1024 entry uses idiom \"watch-marketing\" with no role; all files present; icon-1024.png is 1024x1024"
    fi
fi

# ---------------------------------------------------------------------------
# Check 2 — Watch companion keys in the project file.
#
# The Watch app is embedded in the iOS app (one App Store listing). For
# that, the project must declare which iOS app it belongs to
# (WKCompanionAppBundleIdentifier — missing caused ITMS-90536) and must NOT
# be marked watch-only (WKWatchOnly — YES caused ITMS-90767/90753).
# ---------------------------------------------------------------------------

CHECK="watch-companion-keys"
if grep -q 'INFOPLIST_KEY_WKCompanionAppBundleIdentifier = com.aitechupdate.app;' "$PBXPROJ"; then
    pass "$CHECK" "WKCompanionAppBundleIdentifier = com.aitechupdate.app"
else
    fail "$CHECK" "INFOPLIST_KEY_WKCompanionAppBundleIdentifier = com.aitechupdate.app not found in project.pbxproj (missing causes ITMS-90536)"
fi
if grep -q 'INFOPLIST_KEY_WKWatchOnly = NO;' "$PBXPROJ"; then
    pass "$CHECK" "WKWatchOnly = NO"
else
    fail "$CHECK" "INFOPLIST_KEY_WKWatchOnly = NO not found in project.pbxproj (YES breaks the companion embed: ITMS-90767/90753)"
fi

# ---------------------------------------------------------------------------
# Check 3 — Version parity.
#
# Andrew's rule: every platform target ships the SAME marketing version.
# If any MARKETING_VERSION in the project differs from the others, stop.
# ---------------------------------------------------------------------------

CHECK="version-parity"
VERSIONS=$(grep -o 'MARKETING_VERSION = [^;]*;' "$PBXPROJ" | sed 's/MARKETING_VERSION = //; s/;//' | sort -u)
VERSION_COUNT=$(printf '%s\n' "$VERSIONS" | grep -c .)
if [ "$VERSION_COUNT" -eq 1 ]; then
    pass "$CHECK" "all targets on MARKETING_VERSION $VERSIONS"
else
    fail "$CHECK" "MARKETING_VERSION is not uniform across targets — found: $(printf '%s' "$VERSIONS" | tr '\n' ' ')"
fi

# ---------------------------------------------------------------------------
# Check 4 — Project file sanity.
#
# A hand-edited project.pbxproj with unbalanced braces or quotes fails the
# build with a confusing error. Here: a quick brace/quote balance scan in
# python3, plus the real parser (plutil) when it is available — it always
# is on Apple's macOS build machines.
# ---------------------------------------------------------------------------

CHECK="pbxproj-sanity"
BALANCE=$(python3 - "$PBXPROJ" <<'PYEOF'
import sys

text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
depth = 0
in_string = False
escaped = False
for ch in text:
    if in_string:
        if escaped:
            escaped = False
        elif ch == "\\":
            escaped = True
        elif ch == '"':
            in_string = False
    elif ch == '"':
        in_string = True
    elif ch == "{":
        depth += 1
    elif ch == "}":
        depth -= 1
        if depth < 0:
            print("UNBALANCED")
            sys.exit(0)
if depth != 0 or in_string:
    print("UNBALANCED")
else:
    print("BALANCED")
PYEOF
)
if [ "$BALANCE" = "BALANCED" ]; then
    pass "$CHECK" "project.pbxproj braces/quotes balanced"
else
    fail "$CHECK" "project.pbxproj has unbalanced braces or an unterminated quote"
fi

if command -v plutil >/dev/null 2>&1; then
    if plutil -lint "$PBXPROJ" >/dev/null 2>&1; then
        pass "$CHECK" "plutil parses project.pbxproj"
    else
        fail "$CHECK" "plutil cannot parse project.pbxproj: $(plutil -lint "$PBXPROJ" 2>&1 | head -1)"
    fi
else
    echo "SKIP [$CHECK] plutil not available on this machine (it is present on Apple's build machines)"
fi

# ---------------------------------------------------------------------------
# Check 5 — Every app icon set in the repo has its 1024 file.
#
# The Watch set is covered in detail by Check 1; this sweep covers the
# iOS, Mac and any future icon sets: wherever an AppIcon.appiconset index
# declares a 1024x1024 entry, the referenced file must exist.
# ---------------------------------------------------------------------------

CHECK="all-icon-sets"
find "$REPO_ROOT" -path '*AppIcon.appiconset/Contents.json' -print | while IFS= read -r CONTENTS; do
    ICONSET_DIR=$(dirname "$CONTENTS")
    MISSING=$(python3 - "$CONTENTS" "$ICONSET_DIR" <<'PYEOF'
import json, os, sys

contents_path, iconset_dir = sys.argv[1], sys.argv[2]
try:
    with open(contents_path) as f:
        data = json.load(f)
except Exception as e:
    print("unparseable Contents.json: %s" % e)
    sys.exit(0)
for entry in data.get("images", []):
    if entry.get("size") == "1024x1024":
        name = entry.get("filename")
        if not name:
            print("1024x1024 entry has no filename")
        elif not os.path.isfile(os.path.join(iconset_dir, name)):
            print("1024x1024 file missing: %s" % name)
PYEOF
)
    if [ -n "$MISSING" ]; then
        echo "ICONSET_PROBLEM|$CONTENTS|$MISSING"
    fi
done > /tmp/ci_pre_iconsets.$$.tmp

if [ -s /tmp/ci_pre_iconsets.$$.tmp ]; then
    while IFS='|' read -r _ PATH_PART DETAIL; do
        fail "$CHECK" "$PATH_PART — $DETAIL"
    done < /tmp/ci_pre_iconsets.$$.tmp
else
    pass "$CHECK" "every AppIcon.appiconset has its 1024x1024 file present"
fi
rm -f /tmp/ci_pre_iconsets.$$.tmp

# ---------------------------------------------------------------------------
# Verdict. Any failure anywhere above fails the build, with the full list.
# ---------------------------------------------------------------------------

if [ -n "$FAILURES" ]; then
    echo ""
    echo "ci_pre_xcodebuild: FAILED — fix these before building:"
    echo "$FAILURES"
    exit 1
fi

echo "ci_pre_xcodebuild: all checks passed."
exit 0
