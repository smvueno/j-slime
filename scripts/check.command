#!/bin/zsh
# Builds and tests Slime, saves the output to build/check.log, and rebuilds
# build/Slime.app when every test passes.
cd "$(dirname "$0")/.." || exit 1
mkdir -p build
{
  echo "== swift build $(date)"
  swift build 2>&1
  echo "== build exit: $?"
  echo "== swift test"
  swift test 2>&1
  code=$?
  echo "== test exit: $code"
  if [ $code -eq 0 ]; then
    echo "== make app"
    scripts/make-app.sh 2>&1
    echo "== app exit: $?"
  fi
} > build/check.log 2>&1
echo "DONE" >> build/check.log
osascript -e 'tell application "Terminal" to close (every window whose name contains "check.command")' >/dev/null 2>&1 &
