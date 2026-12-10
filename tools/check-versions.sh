#!/usr/bin/env bash
# Print the newest versions (and checksums) of what iter-sbx installs in the VM, in the
# format of libexec/iter-sbx/guest/versions.sh. Review the output, paste it into that file,
# run 'make check', then 'iter-sbx update' on each sandbox.
#   tools/check-versions.sh            Claude from the "stable" channel (recommended)
#   tools/check-versions.sh latest     Claude from the "latest" channel
set -euo pipefail

CHANNEL="${1:-stable}"
NODE_MAJOR="${NODE_MAJOR:-24}"
CLAUDE_BASE="https://downloads.claude.ai/claude-code-releases"

get() { curl -fsSL --max-time 30 "$1"; }
die() { printf 'check-versions: %s\n' "$*" >&2; exit 1; }

npm_latest() { # npm_latest <package>
  get "https://registry.npmjs.org/$1/latest" | tr -d '\n' \
    | sed -E 's/.*"version"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/'
}

claude_sha() { # claude_sha <manifest json> <platform>
  printf '%s' "$1" | tr -d '\n' \
    | sed -E "s/.*\"$2\"[[:space:]]*:[[:space:]]*\\{[^}]*\"checksum\"[[:space:]]*:[[:space:]]*\"([0-9a-f]{64})\".*/\\1/"
}

node_version="$(get "https://nodejs.org/dist/latest-v${NODE_MAJOR}.x/SHASUMS256.txt" \
  | sed -nE "s/.*node-v(${NODE_MAJOR}\.[0-9]+\.[0-9]+)-linux-x64\.tar\.xz$/\1/p" | head -1)"
[ -n "$node_version" ] || die "could not find the latest Node.js $NODE_MAJOR"
node_sums="$(get "https://nodejs.org/dist/v${node_version}/SHASUMS256.txt")"
node_arm64="$(printf '%s\n' "$node_sums" | awk -v f="node-v${node_version}-linux-arm64.tar.xz" '$2 == f {print $1}')"
node_x64="$(printf '%s\n' "$node_sums" | awk -v f="node-v${node_version}-linux-x64.tar.xz" '$2 == f {print $1}')"

claude_version="$(get "$CLAUDE_BASE/$CHANNEL")"
printf '%s' "$claude_version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || die "unexpected Claude version: $claude_version"
manifest="$(get "$CLAUDE_BASE/$claude_version/manifest.json")"
claude_arm64="$(claude_sha "$manifest" linux-arm64)"
claude_x64="$(claude_sha "$manifest" linux-x64)"

for v in "$node_arm64" "$node_x64" "$claude_arm64" "$claude_x64"; do
  printf '%s' "$v" | grep -Eq '^[0-9a-f]{64}$' || die "could not read a checksum (got: $v)"
done

cat <<EOF
SBX_NODE_VERSION="$node_version"
SBX_NODE_SHA256_ARM64="$node_arm64"
SBX_NODE_SHA256_X64="$node_x64"

SBX_CLAUDE_VERSION="$claude_version"
SBX_CLAUDE_SHA256_ARM64="$claude_arm64"
SBX_CLAUDE_SHA256_X64="$claude_x64"

SBX_CODEX_VERSION="$(npm_latest @openai/codex)"
SBX_GEMINI_VERSION="$(npm_latest @google/gemini-cli)"
SBX_COPILOT_VERSION="$(npm_latest @github/copilot)"
EOF
