#!/usr/bin/env bash
# set-tornadovm-version.sh X.Y.Z: build the suite against TornadoVM release X.Y.Z.
#
# Sets tornadovm.base.version in pom.xml (the jdk21 / jdk22plus suffix is added by the pom from
# the JDK running Maven) and points the README's install and build instructions at X.Y.Z. The
# README's example speedups stay at the release they were measured with.
set -euo pipefail
V=${1:-}
[[ "$V" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "usage: $0 X.Y.Z" >&2; exit 2; }
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
POM=$ROOT/pom.xml
README=$ROOT/README.md

OLD=$(sed -n 's:.*<tornadovm\.base\.version>\([^<]*\)</tornadovm\.base\.version>.*:\1:p' "$POM" | head -1)
[ -n "$OLD" ] || { echo "$POM has no tornadovm.base.version property" >&2; exit 1; }

# sed -i differs between GNU and BSD; write through a temporary file instead.
replace() {
  local file=$1 script=$2 tmp
  tmp=$(mktemp)
  sed -E "$script" "$file" > "$tmp" && cat "$tmp" > "$file" && rm -f "$tmp"
}

replace "$POM" "s|<tornadovm\.base\.version>[^<]*</tornadovm\.base\.version>|<tornadovm.base.version>$V</tornadovm.base.version>|"
grep -q "<tornadovm.base.version>$V</tornadovm.base.version>" "$POM" || { echo "failed to set tornadovm.base.version" >&2; exit 1; }

if [ "$OLD" != "$V" ] && [ -f "$README" ]; then
  OLD_RE=${OLD//./\\.}
  # Every mention except the measured example ("For example, with TornadoVM X.Y.Z (...) on ...").
  replace "$README" "/For example, with TornadoVM/!s/(^|[^0-9.])${OLD_RE}([^0-9]|\$)/\1${V}\2/g"
fi
echo "tornadovm.base.version: ${OLD} -> ${V}"
