#!/bin/bash
# Fast checks that need no build. usage: scripts/check.sh [--no-project]
set -uo pipefail
cd "$(dirname "$0")/.."
status=0

python3 scripts/lint.py || status=1

if [ "${1:-}" != --no-project ]; then
  if command -v xcodegen >/dev/null; then
    project=FoLog.xcodeproj/project.pbxproj
    backup=$(mktemp)
    cp "$project" "$backup"
    if ! xcodegen generate --quiet; then
      echo "project: xcodegen could not read project.yml"; status=1
    elif ! cmp -s "$project" "$backup"; then
      cp "$backup" "$project"
      echo "project: FoLog.xcodeproj is behind project.yml or the source folders. Run: xcodegen generate"; status=1
    fi
    rm -f "$backup"
  else
    echo "project: skipped (xcodegen is not installed)"
  fi
fi

[ $status -eq 0 ] && echo "check: ok"
exit $status
