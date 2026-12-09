#!/bin/bash
REPO="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
VERSION=0.0.0
BUILD=0
if git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1; then
  BUILD="$(git -C "$REPO" rev-list --count HEAD 2>/dev/null)" || BUILD=0
  [ -n "$BUILD" ] || BUILD=0
  TAG="$(git -C "$REPO" describe --tags --abbrev=0 --match 'v[0-9]*.[0-9]*.[0-9]*' 2>/dev/null)" || TAG=""
  if [[ "$TAG" =~ ^v([0-9]+\.[0-9]+\.[0-9]+) ]]; then VERSION="${BASH_REMATCH[1]}"; fi
fi
echo "$VERSION $BUILD"
exit 0
