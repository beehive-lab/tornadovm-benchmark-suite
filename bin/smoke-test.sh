#!/usr/bin/env bash
# smoke-test.sh: run every benchmark once at a small size, with result validation, and fail if
# any of them does not run on a TornadoVM device.
#
# Needs a built suite (mvn package) and a TornadoVM SDK: `tornado` on the PATH, TORNADOVM_HOME
# and JAVA_HOME set. The logs go to $SMOKE_LOG_DIR (default: benchmarks_results/smoke).
#
# A benchmark fails when its JVM exits non-zero or times out, when it prints an exception, when
# no "Performance: ... device=" line comes out (TornadoVM did not run it), when a time is NaN,
# or when its validation prints false. bin/tornado-benchmarks.py ignores exit codes and the
# runner catches exceptions, so these checks read the output instead. A double-precision
# benchmark on a device without FP64 is reported as skipped, not failed.
#
# SMOKE_SIZES picks the sizes: "small" (the default) to check that everything runs, or "history"
# for the sizes the performance history (bin/perf-history.py) is measured at: large enough for the
# device time to count, and quick enough to run for every TornadoVM release and SDK.
#
#   bin/smoke-test.sh                          all benchmarks, small sizes
#   bin/smoke-test.sh sgemm nbody              only these
#   SMOKE_SIZES=history bin/smoke-test.sh      all benchmarks, history sizes
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
LOG_DIR=${SMOKE_LOG_DIR:-$ROOT/benchmarks_results/smoke}
JVM_FLAGS=${SMOKE_JVM_FLAGS:-"-Xms1G -Xmx4G"}
TIMEOUT=${SMOKE_TIMEOUT:-600}
SIZES=${SMOKE_SIZES:-small}

# <name> <iterations> <sizes...>, in the argument order each benchmark's parseArgs expects.
SMALL_SIZES=(
  "saxpy 5 4096"
  "addImage 5 256 256"
  "stencil 5 4096"
  "convolvearray 5 256 256 5"
  "convolveimage 5 256 256 5"
  "blackscholes 5 4096"
  "montecarlo 5 4096"
  "blurFilter 5 256"
  "renderTrack 5 256"
  "euler 2 32"
  "nbody 5 1024"
  "sgemm 5 128 128"
  "dgemm 5 128 128"
  "mandelbrot 5 256"
  "dft 5 512"
  "juliaset 5 256"
)

# Each benchmark's default size (what its parseArgs uses with no arguments, and what
# bin/tornado-benchmarks.py runs), written out so the history keeps measuring the same thing if a
# default changes. Where the serial Java reference is slow, fewer iterations: mandelbrot and
# juliaset would otherwise take minutes, and juliaset runs at 4096 rather than 8192.
# Changing an entry starts a new line in the history: its params are part of what it measures.
HISTORY_SIZES=(
  "saxpy 101 16777216"
  "addImage 101 2048 2048"
  "stencil 101 1048576"
  "convolvearray 100 2048 2048 5"
  "convolveimage 100 2048 2048 5"
  "blackscholes 100 8192"
  "montecarlo 41 8192"
  "blurFilter 11 512"
  "renderTrack 51 8192"
  "euler 16 128"
  "nbody 51 16384"
  "sgemm 20 512 512"
  "dgemm 20 512 512"
  "mandelbrot 21 512"
  "dft 15 8192"
  "juliaset 11 4096"
)

case "$SIZES" in
  small) ENTRIES=("${SMALL_SIZES[@]}") ;;
  history) ENTRIES=("${HISTORY_SIZES[@]}") ;;
  *) echo "SMOKE_SIZES must be small or history (got '$SIZES')" >&2; exit 2 ;;
esac

command -v tornado > /dev/null || { echo "tornado is not on the PATH: install a TornadoVM SDK first" >&2; exit 2; }
[ -f "$ROOT/target/tornadovm-benchmark-suite.jar" ] || { echo "target/tornadovm-benchmark-suite.jar is missing: run mvn package first" >&2; exit 2; }

TIMEOUT_CMD=()
if command -v timeout > /dev/null; then
  TIMEOUT_CMD=(timeout "$TIMEOUT")
elif command -v gtimeout > /dev/null; then
  TIMEOUT_CMD=(gtimeout "$TIMEOUT")
fi

mkdir -p "$LOG_DIR"

# Backend of each TornadoVM device ("0:0 OpenCL"), from `tornado --devices`: device names do not
# always say it (NVIDIA names its OpenCL platform "NVIDIA CUDA").
BACKENDS=$(tornado --devices 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | awk '
  /^Driver: / { backend = $2 }
  /Tornado device=/ { sub(/.*Tornado device=/, ""); print $1, backend }')

SUMMARY=$LOG_DIR/summary.md
{
  echo "| Benchmark | Params | Result | Device | Speedup (median) |"
  echo "|---|---|---|---|---|"
} > "$SUMMARY"

FAILED=()
for entry in "${ENTRIES[@]}"; do
  name=${entry%% *}
  if [ $# -gt 0 ] && [[ ! " $* " =~ " $name " ]]; then
    continue
  fi
  log=$LOG_DIR/$name.log
  echo "::group::$name ($entry)"
  ${TIMEOUT_CMD[@]+"${TIMEOUT_CMD[@]}"} tornado --module-path "$ROOT/target/tornadovm-benchmark-suite.jar:$ROOT/target/lib" \
    --jvm="$JVM_FLAGS -Dtornado.recover.bailout=False -Dtornado.benchmarks.validate=True" \
    -m tornado.benchmark.suite/uk.ac.manchester.tornado.benchmarks.BenchmarkRunner \
    --params="$entry" > "$log" 2>&1
  status=$?
  cat "$log"
  echo "::endgroup::"

  reasons=()
  [ $status -eq 124 ] && reasons+=("timed out after ${TIMEOUT}s")
  [ $status -ne 0 ] && [ $status -ne 124 ] && reasons+=("exit code $status")
  grep -qE '(^|[[:space:]])([[:alnum:]_$]+\.)*[[:alnum:]_$]*(Exception|Error)(:|$)' "$log" && reasons+=("exception")
  # The runner prints each device result over two lines (the second starts with ", speedupAvg=").
  device_lines=$(awk '/^Performance: bm=.*, device=/ { line = $0; if ((getline next_line) > 0 && next_line ~ /^,/) line = line next_line; print line }' "$log")
  [ -z "$device_lines" ] && reasons+=("no TornadoVM result")
  grep -qiE '^Performance: .*=NaN' "$log" && reasons+=("NaN time")
  grep -qiE 'Number validation: (false|.* vs )|Is correct\?: false' "$log" && reasons+=("validation failed")

  # One entry per device, joined with <br> so each benchmark stays one table row.
  device=$(echo "$device_lines" | sed -n 's/.*device=\([0-9]*:[0-9]*\),.*deviceName= *\(.*\)$/\1 \2/p' \
    | BACKENDS="$BACKENDS" awk '
        BEGIN { n = split(ENVIRON["BACKENDS"], rows, "\n"); for (i = 1; i <= n; i++) { split(rows[i], f, " "); backend[f[1]] = f[2] } }
        { id = $1; sub(/^[^ ]* /, ""); printf "%s%s %s%s", (NR > 1 ? "<br>" : ""), id, (id in backend ? "(" backend[id] ") " : ""), $0 }')
  speedup=$(echo "$device_lines" | sed -n 's/.*speedupMedian=\([^,]*\),.*/\1/p' | awk 'NR > 1 { printf "<br>" } { printf "%.2f", $0 }')
  if grep -q 'TornadoDeviceFP64NotSupported' "$log"; then
    # A double-precision kernel on a device without FP64 (e.g. Apple GPUs): not a TornadoVM bug.
    result="skipped: the device does not support FP64"
    echo "::warning title=$name::$result"
  elif [ ${#reasons[@]} -eq 0 ]; then
    result="pass"
  else
    result="FAIL: ${reasons[0]}"
    for reason in "${reasons[@]:1}"; do result="$result, $reason"; done
    FAILED+=("$name")
    echo "::error title=$name::$result (log: $log)"
  fi
  echo "| \`$name\` | \`$entry\` | $result | ${device:--} | ${speedup:--} |" >> "$SUMMARY"
done

echo
cat "$SUMMARY"
if [ ${#FAILED[@]} -gt 0 ]; then
  echo
  echo "Failed: ${FAILED[*]}"
  exit 1
fi
