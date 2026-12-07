#!/bin/zsh
# Runs `swift test --skip-build` and watches the run.
#
# When the test output does not change for QUIET_SECONDS and the test process
# uses no CPU, the script writes `sample <pid>` of each test process and the
# tests that started and did not end, into the folder of the run. One run of
# this package stopped at 0 % CPU with no evidence; this script keeps the
# evidence of such a run.
#
# At the end, the script prints the issues of the run.
#
# Use: scripts/watch-tests.sh [arguments of swift test, for example --filter X]
# Build first with `swift build --build-tests`: this script does not build.
#
# QUIET_SECONDS: 90 s, the value of the helper of the earlier session of this
# package (decision of the coordinator of the workspace, 2026-12-07). It is the
# time with no output before the script takes a sample; it does not stop the
# run.

set -u
QUIET_SECONDS=${QUIET_SECONDS:-90}
RUN_DIR=$(mktemp -d "${TMPDIR:-/tmp}/watch-tests.XXXXXX")
LOG="$RUN_DIR/test.log"
echo "watch-tests: run folder $RUN_DIR"

swift test --skip-build "$@" >"$LOG" 2>&1 &
TEST_PID=$!

# The process ids of the process tree under $1.
descendants() {
  local kids
  kids=$(pgrep -P "$1")
  for k in ${(f)kids}; do
    echo "$k"
    descendants "$k"
  done
}

# The tests that started and did not end (swift-testing and XCTest lines).
open_tests() {
  grep -E "Test (Case )?'?[^ ]+'? started|Test [^ ]+ started" "$LOG" \
    | sed -E 's/.*Test (Case )?//; s/ started.*//' | sort -u >"$RUN_DIR/started"
  grep -E "(passed|failed|skipped)" "$LOG" \
    | sed -E 's/.*Test (Case )?//; s/ (passed|failed|skipped).*//' | sort -u >"$RUN_DIR/ended"
  comm -23 "$RUN_DIR/started" "$RUN_DIR/ended"
}

last_size=-1
quiet=0
sampled=0
while kill -0 "$TEST_PID" 2>/dev/null; do
  sleep 5
  size=$(stat -f %z "$LOG")
  if [[ "$size" == "$last_size" ]]; then
    quiet=$((quiet + 5))
  else
    quiet=0
    sampled=0
    last_size=$size
  fi
  if (( quiet >= QUIET_SECONDS && sampled == 0 )); then
    pids=$(descendants "$TEST_PID")
    cpu=0
    for p in ${(f)pids}; do
      c=$(ps -o %cpu= -p "$p" 2>/dev/null | tr -d ' ')
      [[ -n "$c" ]] && cpu=$(echo "$cpu + $c" | bc)
    done
    if [[ $(echo "$cpu < 1" | bc) == 1 ]]; then
      echo "watch-tests: no output for ${quiet}s and ${cpu}% CPU; sampling"
      for p in ${(f)pids}; do
        sample "$p" 5 -file "$RUN_DIR/sample.$p.txt" >/dev/null 2>&1
        echo "watch-tests: sample of $p in $RUN_DIR/sample.$p.txt"
      done
      echo "watch-tests: open tests:"
      open_tests | tee "$RUN_DIR/open-tests.txt"
      sampled=1
    fi
  fi
done
wait "$TEST_PID"
STATUS=$?

echo "watch-tests: exit status $STATUS"
grep -E "error:|✘|failed|recorded an issue" "$LOG" | grep -v "^.*passed" | head -200
tail -3 "$LOG"
echo "watch-tests: full log $LOG"
exit $STATUS
