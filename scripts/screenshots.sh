#!/bin/bash
# Runs the app's own screenshot tour. After a crash it prints where it happened and carries on
# with the next world; fails if there was one.
#   scripts/screenshots.sh <folder> <seconds> [again]     again: start over until the time is up
OUT=$1 END=$((SECONDS + $2)) AGAIN=$3
APP=build/Build/Products/Release/Pedly.app/Contents/MacOS/Pedly
CRASHES=0 FROM=0 ROUNDS=0
while :; do
  BIKEINSIDE_SCREENSHOTS="$PWD/$OUT" BIKEINSIDE_SHOTS_FROM=$FROM "$APP" &
  PID=$!
  while kill -0 $PID 2>/dev/null && [ $SECONDS -lt $END ]; do sleep 1; done
  if kill $PID 2>/dev/null; then
    wait $PID
    [ -n "$AGAIN" ] || echo "::warning::Screenshots ran out of time"
    break
  fi
  wait $PID
  CODE=$?
  if [ $CODE = 0 ]; then
    ROUNDS=$((ROUNDS + 1)) FROM=0
    [ -n "$AGAIN" ] && continue
    break
  fi
  CRASHES=$((CRASHES + 1))
  TOUR=$(cat "$OUT/tour.txt" 2>/dev/null || echo 0)
  echo "::error::Pedly crashed (exit $CODE) in world $TOUR"
  python3 scripts/crash_report.py "$APP" "$OUT"
  FROM=$((TOUR + 1))
  [ $CRASHES -lt 4 ] || break
done
echo "$ROUNDS whole rounds, $CRASHES crashes"
ls -la "$OUT"
cat fake_rider.log
[ $CRASHES = 0 ]
