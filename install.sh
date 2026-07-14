#!/usr/bin/env bash

set -euo pipefail

VERSION="${CODEX_WORKTREE_VERSION:-0.1.0}"
PREFIX="${PREFIX:-$HOME/.local}"
DESTINATION="$PREFIX/bin/codex-worktree"
REPOSITORY_URL="https://github.com/sunny36/codex-worktree"
SCRIPT_DIR=""
TEMP_DIR=""

if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
fi

cleanup() {
  if [[ -n "$TEMP_DIR" ]]; then
    rm -rf "$TEMP_DIR"
  fi
}
trap cleanup EXIT

mkdir -p "$(dirname "$DESTINATION")"

if [[ -n "$SCRIPT_DIR" && -f "$SCRIPT_DIR/bin/codex-worktree" ]]; then
  SOURCE="$SCRIPT_DIR/bin/codex-worktree"
else
  command -v curl >/dev/null 2>&1 || {
    echo "install: curl is required for remote installation" >&2
    exit 1
  }

  TEMP_DIR="$(mktemp -d)"
  SOURCE="$TEMP_DIR/codex-worktree"
  CHECKSUM="$TEMP_DIR/codex-worktree.sha256"
  RELEASE_URL="$REPOSITORY_URL/releases/download/v$VERSION"

  curl -fsSL "$RELEASE_URL/codex-worktree" -o "$SOURCE"
  curl -fsSL "$RELEASE_URL/codex-worktree.sha256" -o "$CHECKSUM"

  EXPECTED="$(awk '{print $1}' "$CHECKSUM")"
  if command -v shasum >/dev/null 2>&1; then
    ACTUAL="$(shasum -a 256 "$SOURCE" | awk '{print $1}')"
  elif command -v sha256sum >/dev/null 2>&1; then
    ACTUAL="$(sha256sum "$SOURCE" | awk '{print $1}')"
  else
    echo "install: shasum or sha256sum is required to verify the download" >&2
    exit 1
  fi

  [[ "$EXPECTED" == "$ACTUAL" ]] || {
    echo "install: checksum verification failed" >&2
    exit 1
  }
fi

install -m 0755 "$SOURCE" "$DESTINATION"
printf 'Installed codex-worktree %s to %s\n' "$VERSION" "$DESTINATION"

case ":$PATH:" in
  *":$PREFIX/bin:"*) ;;
  *) printf 'Add %s/bin to your PATH to use codex-worktree.\n' "$PREFIX" ;;
esac
