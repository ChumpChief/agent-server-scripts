#!/usr/bin/env bash
#
# init_sandbox.sh — One-shot sandbox initialization.
#
# This script runs INSIDE a freshly created microsandbox (invoked via
# `msb exec`). It performs all in-sandbox provisioning in a single,
# ordered, testable pass instead of a series of discrete host-side
# `msb exec` calls.
#
# Usage (inside the sandbox):
#   init_sandbox.sh [--git-name NAME] [--git-email EMAIL]
#                   [--workdir DIR] [--packages "pkg1 pkg2 ..."]
#                   [--llama-url URL]
#
# All options are optional; sensible defaults are used when omitted.
# Configuration values are passed explicitly by the host-side `sandbox`
# script, so host env vars (GIT_USER_NAME, GIT_USER_EMAIL, ...) have a
# clear, visible path into the sandbox.
#
set -euo pipefail

log() { echo "[init] $*"; }
die() { echo "[init] ERROR: $*" >&2; exit 1; }

# ──────────────────────────────────────────────────────────────
# Defaults (host script normally passes these explicitly)
# ──────────────────────────────────────────────────────────────

GIT_NAME="ChumpChief-bot"
GIT_EMAIL="chump.chief.bot@gmail.com"
WORKDIR="$HOME/git"
PACKAGES="gh neovim git curl jq tmux build-essential fd-find ripgrep"
LLAMA_URL=""

usage() {
    # Print the header comment block (lines 3-18 of this file) with the
    # leading "# " stripped. Note: the line range is hardcoded, so keep it
    # in sync if the header comment changes.
    sed -n '3,18p' "$0" | sed 's/^# \?//'
}

# ──────────────────────────────────────────────────────────────
# Argument parsing
# ──────────────────────────────────────────────────────────────

while [[ $# -gt 0 ]]; do
    case "$1" in
        --git-name)  GIT_NAME="${2:?}"; shift 2 ;;
        --git-email) GIT_EMAIL="${2:?}"; shift 2 ;;
        --workdir)   WORKDIR="${2:?}"; shift 2 ;;
        # --packages may legitimately be empty ("install nothing"); other
        # options require a non-empty value
        --packages)  PACKAGES="${2-}"; shift 2 ;;
        --llama-url) LLAMA_URL="${2:?}"; shift 2 ;;
        -h|--help)   usage; exit 0 ;;
        *)           die "Unknown option: $1 (see --help)" ;;
    esac
done

# Expand a leading ~ in WORKDIR (mkdir/redirects don't do it for us)
WORKDIR="${WORKDIR/#\~/$HOME}"

# ──────────────────────────────────────────────────────────────
# 1. System packages
# ──────────────────────────────────────────────────────────────

log "Running apt-get update..."
apt-get update

log "Running apt-get upgrade..."
DEBIAN_FRONTEND=noninteractive apt-get upgrade -y

if [[ -n "$PACKAGES" ]]; then
    log "Installing packages: ${PACKAGES}"
    # shellcheck disable=SC2086  # PACKAGES is intentionally word-split
    DEBIAN_FRONTEND=noninteractive apt-get install -y $PACKAGES
fi

# Clean up orphans left behind by the upgrade and install transactions
# (safe: only removes auto-installed deps nothing requires anymore)
log "Removing orphaned packages..."
DEBIAN_FRONTEND=noninteractive apt-get autoremove -y

# Debian's fd-find package installs as 'fdfind'; symlink it as 'fd'
if command -v fdfind &>/dev/null; then
    log "Linking fdfind as fd..."
    ln -sf /usr/bin/fdfind /usr/local/bin/fd
fi

# ──────────────────────────────────────────────────────────────
# 2. Git identity and defaults (values passed from the host via --git-name/--git-email flags)
# ──────────────────────────────────────────────────────────────

log "Configuring git user identity: ${GIT_NAME} <${GIT_EMAIL}>"
git config --global user.name "$GIT_NAME"
git config --global user.email "$GIT_EMAIL"
git config --global init.defaultBranch main

# ──────────────────────────────────────────────────────────────
# 3. nvm + Node.js LTS
# ──────────────────────────────────────────────────────────────

log "Installing nvm..."
NVM_VERSION=$(curl -fs https://api.github.com/repos/nvm-sh/nvm/releases/latest | jq -r '.tag_name // empty')
if [[ ! "$NVM_VERSION" =~ ^v[0-9]+\.[0-9]+ ]]; then
    die "Could not determine latest nvm version (got: '${NVM_VERSION}')"
fi
curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/${NVM_VERSION}/install.sh" | bash

export NVM_DIR="$HOME/.nvm"
# shellcheck source=/dev/null
\. "$NVM_DIR/nvm.sh"

log "Installing Node.js LTS..."
nvm install --lts
nvm alias default 'lts/*'

# ──────────────────────────────────────────────────────────────
# 4. pi + pi-llama-cpp extension
# ──────────────────────────────────────────────────────────────

log "Installing pi..."
npm install -g --ignore-scripts @earendil-works/pi-coding-agent

log "Installing pi-llama-cpp..."
pi install npm:pi-llama-cpp

# ──────────────────────────────────────────────────────────────
# 5. Default working directory + login cd
# ──────────────────────────────────────────────────────────────

log "Creating workdir ${WORKDIR}..."
mkdir -p "$WORKDIR"

if ! grep -qxF "cd ${WORKDIR}" "$HOME/.bashrc" 2>/dev/null; then
    echo "cd ${WORKDIR}" >> "$HOME/.bashrc"
fi

# ──────────────────────────────────────────────────────────────
# 6. gh credential helper (uses GITHUB_TOKEN injected via msb --secret)
# ──────────────────────────────────────────────────────────────

if [[ -n "${GITHUB_TOKEN:-}" ]]; then
    log "Configuring gh credential helper..."
    gh auth setup-git
fi

# ──────────────────────────────────────────────────────────────
# 7. pi settings and global AGENTS.md
# ──────────────────────────────────────────────────────────────

# Place the global AGENTS.md staged by the host at /tmp/AGENTS.md under
# $HOME/.pi/agent
if [[ -f /tmp/AGENTS.md ]]; then
    mkdir -p "$HOME/.pi/agent"
    mv /tmp/AGENTS.md "$HOME/.pi/agent/AGENTS.md"
fi

if [[ -n "$LLAMA_URL" ]]; then
    log "Configuring llama.cpp server URL: ${LLAMA_URL}"
    mkdir -p "$HOME/.pi/agent"
    SETTINGS="$HOME/.pi/agent/settings.json"
    # Create an empty settings file if pi hasn't made one yet
    [[ -f "$SETTINGS" ]] || echo '{}' > "$SETTINGS"
    jq --arg url "$LLAMA_URL" '.llamaServerUrl = $url' "$SETTINGS" > "${SETTINGS}.tmp" \
        && mv "${SETTINGS}.tmp" "$SETTINGS"
fi

log "Sandbox initialization complete."
