#!/bin/bash
# Agent installers. Sourced by provision.sh (runs as root inside the VM).
# Everything is installed under /usr/local, which the agent user can run but not modify.
# Versions and checksums are pinned in versions.sh.
#
# Do not call these functions with '||' or inside 'if': that turns off 'set -e' inside
# them, and a failed download or checksum would no longer stop the script.

HERE_AGENTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=libexec/iter-sbx/guest/versions.sh
. "$HERE_AGENTS/versions.sh"

# Records which version of each component is installed, so 'iter-sbx update'
# only reinstalls what changed in versions.sh.
SBX_STAMP_DIR=/usr/local/lib/iter-sbx/installed

sbx_arch() { # node/claude naming: arm64 | x64
  case "$(uname -m)" in
    aarch64|arm64) echo "arm64" ;;
    x86_64|amd64)  echo "x64" ;;
    *) echo "iter-sbx: unsupported CPU architecture: $(uname -m)" >&2; return 1 ;;
  esac
}

# sbx_is_current <component> <version>: true if already installed at that version
# (and --upgrade-agents was not given).
sbx_is_current() {
  [ "${ITER_SBX_UPGRADE:-0}" != "1" ] && [ "$(cat "$SBX_STAMP_DIR/$1" 2>/dev/null)" = "$2" ]
}
sbx_stamp() { mkdir -p "$SBX_STAMP_DIR"; printf '%s\n' "$2" > "$SBX_STAMP_DIR/$1"; }

# sbx_download <url> <file> <sha256>: download and verify, or stop with a clear error.
sbx_download() {
  local url="$1" file="$2" sha="$3"
  curl -fsSL --retry 3 "$url" -o "$file"
  if ! printf '%s  %s\n' "$sha" "$file" | sha256sum -c - >/dev/null 2>&1; then
    echo "iter-sbx: checksum mismatch for $url" >&2
    echo "iter-sbx: expected $sha, got $(sha256sum "$file" | cut -d' ' -f1)" >&2
    rm -f "$file"
    return 1
  fi
}

sbx_install_node() {
  if [ "$(node --version 2>/dev/null)" = "v$SBX_NODE_VERSION" ]; then return 0; fi
  local arch sha file tmp
  arch="$(sbx_arch)"
  if [ "$arch" = "arm64" ]; then sha="$SBX_NODE_SHA256_ARM64"; else sha="$SBX_NODE_SHA256_X64"; fi
  file="node-v${SBX_NODE_VERSION}-linux-${arch}.tar.xz"
  tmp="$(mktemp -d)"
  sbx_download "https://nodejs.org/dist/v${SBX_NODE_VERSION}/$file" "$tmp/$file" "$sha"
  tar -xJf "$tmp/$file" -C /usr/local --strip-components=1 \
    --exclude='*/CHANGELOG.md' --exclude='*/README.md' --exclude='*/LICENSE'
  rm -rf "$tmp"
  echo "  node $(node --version)"
}

# Claude Code: the native binary is downloaded directly (no install.sh), checked against
# the pinned checksum and placed in /usr/local/bin. The agent runs it with
# DISABLE_AUTOUPDATER=1, so it stays at the pinned version.
sbx_install_claude() {
  if sbx_is_current claude "$SBX_CLAUDE_VERSION"; then return 0; fi
  local arch sha tmp
  arch="$(sbx_arch)"
  if [ "$arch" = "arm64" ]; then sha="$SBX_CLAUDE_SHA256_ARM64"; else sha="$SBX_CLAUDE_SHA256_X64"; fi
  tmp="$(mktemp -d)"
  sbx_download "https://downloads.claude.ai/claude-code-releases/${SBX_CLAUDE_VERSION}/linux-${arch}/claude" \
    "$tmp/claude" "$sha"
  install -m 755 "$tmp/claude" /usr/local/bin/claude
  rm -rf "$tmp"
  sbx_stamp claude "$SBX_CLAUDE_VERSION"
}

sbx_install_npm_agent() { # sbx_install_npm_agent <name> <package> <version>
  local name="$1" package="$2" version="$3"
  if sbx_is_current "$name" "$version"; then return 0; fi
  sbx_install_node
  npm install -g --no-fund --no-audit "$package@$version" >/dev/null
  sbx_stamp "$name" "$version"
}

sbx_install_agent() {
  case "$1" in
    claude)  sbx_install_claude ;;
    codex)   sbx_install_npm_agent codex   "@openai/codex"      "$SBX_CODEX_VERSION" ;;
    gemini)  sbx_install_npm_agent gemini  "@google/gemini-cli" "$SBX_GEMINI_VERSION" ;;
    copilot) sbx_install_npm_agent copilot "@github/copilot"    "$SBX_COPILOT_VERSION" ;;
    *) echo "iter-sbx: unknown agent: $1" >&2; return 1 ;;
  esac
  echo "  $1: $(cat "$SBX_STAMP_DIR/$1")"
}
