#!/bin/zsh
# Checks that Griasa's Claude Code / Codex calls still start lean: one real
# one-word call per installed CLI, with the app's own flags (CLIFlags.swift),
# failing if a flag is rejected or the input tokens pass the ceiling.
# Uses your CLI login and spends one tiny request per CLI.
#
#   Support/cli-canary.sh            # both
#   Support/cli-canary.sh claude     # one
set -e
cd "$(dirname "$0")/.."
BIN="${TMPDIR:-/tmp}/griasa-cli-canary"
swiftc -O Sources/Griasa/CLIFlags.swift Support/canary/main.swift -o "$BIN"
exec "$BIN" "$@"
