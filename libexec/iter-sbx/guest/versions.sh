#!/bin/bash
# Pinned versions of everything iter-sbx installs inside the VM.
# Sourced by agents.sh. To upgrade: run tools/check-versions.sh, paste its output here,
# run 'make check', then 'iter-sbx update' on each sandbox.
# shellcheck disable=SC2034  # used by agents.sh

# Node.js (needed by codex, gemini and copilot). Checksums from
# https://nodejs.org/dist/v$SBX_NODE_VERSION/SHASUMS256.txt
SBX_NODE_VERSION="24.24.0"
SBX_NODE_SHA256_ARM64="1d72b6c0f94bed300f455af7a57c373b1b899cf6768c51176b336a200db5de31"
SBX_NODE_SHA256_X64="e18f625c59096773a08eabc889e41a9b44a265478ca3ad36441b66f8216dde17"

# Claude Code native binary. Checksums from
# https://downloads.claude.ai/claude-code-releases/$SBX_CLAUDE_VERSION/manifest.json
SBX_CLAUDE_VERSION="2.1.332"
SBX_CLAUDE_SHA256_ARM64="50c305fcb8912851ce774429131d94ed6f84edbe3d8d0ed7a59dade5d893acc0"
SBX_CLAUDE_SHA256_X64="a2df1f41bb00250992926420d0063f89b127cb81abdd284dbefb80c50ff1d026"

# npm packages (exact versions; their dependencies are resolved by npm at install time)
SBX_CODEX_VERSION="0.175.0"
SBX_GEMINI_VERSION="0.73.0"
SBX_COPILOT_VERSION="1.0.124"
