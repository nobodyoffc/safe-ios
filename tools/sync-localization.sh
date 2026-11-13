#!/bin/sh
# Rebuild the borrowed part of the Chinese string table.
#
#   tools/sync-localization.sh [path-to-freer-ios]
#
# Keeps everything above the "from Freer for iOS's table" line in
# Safe/Localization/zh-Hans.lproj/Localizable.strings — Safe's own entries —
# and replaces what follows with Freer for iOS's current table, less the
# keys Safe already translates above (its own wording wins).
set -eu
cd "$(dirname "$0")/.."
FREER="${1:-../freerforios}"
SRC="$FREER/Freer/Localization/zh-Hans.lproj/Localizable.strings"
OUT="Safe/Localization/zh-Hans.lproj/Localizable.strings"
python3 - "$SRC" "$OUT" <<'PY'
import re, sys
src, out = sys.argv[1], sys.argv[2]
mark = "/* ---- from Freer for iOS's table ---- */"
text = open(out, encoding="utf-8").read()
head = text.split(mark)[0]
entry = re.compile(r'^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)";\s*$')
mine = {m.group(1) for m in map(entry.match, head.splitlines()) if m}
lines, seen = [], set(mine)
for line in open(src, encoding="utf-8").read().splitlines():
    m = entry.match(line)
    if not m:
        continue
    if m.group(1) in seen:
        continue
    seen.add(m.group(1))
    lines.append(line)
open(out, "w", encoding="utf-8").write(head + mark + "\n\n" + "\n".join(lines) + "\n")
PY
plutil -lint "$OUT"
