# Agent Server Scripts

Scripts for setting up a host machine and provisioning isolated [microsandbox](https://docs.microsandbox.dev) containers that run [pi](https://github.com/earendil-works/pi-coding-agent) development agents against a local LLM.

## Architecture

```
Host Machine ──(microsandbox)──► Sandboxed Dev Agent
                                    │
                                    └──► llama.cpp (external GPU server)
```

- The host runs **microsandbox** (msb), which manages lightweight OCI containers
- Each sandbox is a Debian container with Node.js, neovim, and pi pre-installed
- An external llama.cpp server provides the LLM backend for the agent

## Quick Start

On a bare host, bootstrap everything in one line:

```bash
wget -qO- https://raw.githubusercontent.com/ChumpChief/agent-server-scripts/main/host_scripts/setup_host | bash
```

This installs `curl`, `git`, `wget`, `jq`, `openssh-server`, Node.js (via nvm), microsandbox, and downloads scripts from the repo into `~/bin`. After setup, run `. ~/.bashrc` then `sandbox provision`.

## Setup

### 1. Prepare the host

Run the one-liner from Quick Start, or clone the repo and run:

```bash
./host_scripts/setup_host
```

Either way, this updates system packages, installs `curl`, `git`, `wget`, `jq`, `openssh-server`, Node.js (via nvm, latest LTS), and microsandbox globally. Downloads the latest scripts from the repo into `~/bin` (added to PATH). Re-run anytime to update.

### 2. Provision a sandbox

```bash
sandbox provision
```

Runs an interactive prompt that collects:

1. **Sandbox name** — unique identifier for the container
2. **AI server** — host and port of your llama.cpp server
3. **GitHub token** (optional) — classic PAT with `repo` and `workflow` scopes

Provisioning installs the following inside the sandbox:
- APT packages (gh, neovim, git, curl, jq, tmux, build-essential, fd-find, ripgrep)
- nvm + Node.js (latest LTS)
- [pi](https://github.com/earendil-works/pi-coding-agent) (global npm install)
- `pi-llama-cpp` extension
- Git user identity (configurable via env vars) and default branch (`main`)
- llama.cpp server URL in pi settings
- Default working directory set to `~/git` on SSH login

### 3. Extract the sandbox workdir to the host

```bash
sandbox extract <name>    # sandbox workdir → ~/sandboxes/<name> on the host
```

The destination directory is wiped first, so it's an exact copy of the sandbox
workdir with no stale files left over. Override the destination root with the
`SANDBOX_DIR` environment variable.

## Day-to-Day

After provisioning, use `msb` directly for routine operations:

```bash
msb ssh my-dev-agent      # interactive shell
msb exec my-dev-agent -- nvim
msb stop my-dev-agent
```

## Configuration

Key settings in `sandbox` are overridable via environment variables:

| Variable | Default | Description |
|---|---|---|
| `IMAGE` | `debian` | Base OCI image |
| `CPUS` | `2` | CPU count |
| `MEMORY` | `2G` | Memory limit |
| `OCI_UPPER_SIZE` | `8G` | OCI upper filesystem size |
| `PACKAGES` | `gh neovim git curl jq tmux build-essential fd-find ripgrep` | APT packages to install |
| `SANDBOX_SHELL` | `/bin/bash` | Default shell for interactive sessions (not `$SHELL`, which is the user's login shell) |
| `WORKDIR` | `~/git` | Default working directory (SFTP) / SSH login cd target |
| `SANDBOX_DIR` | `~/sandboxes` | Host directory where `sandbox extract` places sandbox workdirs |
| `GIT_USER_NAME` | `ChumpChief-bot` | Git user name |
| `GIT_USER_EMAIL` | `chump.chief.bot@gmail.com` | Git user email |
| `LLAMA_HOST` | — | Hostname of the llama.cpp server; skips the host prompt if set |
| `LLAMA_PORT` | — | Port of the llama.cpp server; skips the port prompt if set |

The `provision` command also prompts interactively for:

| Prompt | Env override | Description |
|---|---|---|
| Sandbox name | — | Unique container name |
| llama.cpp host | `LLAMA_HOST` | Hostname of the llama.cpp server (prompted only if unset) |
| llama.cpp port | `LLAMA_PORT` | Port of the llama.cpp server (prompted only if unset) |
| GitHub token | `GITHUB_TOKEN` | Classic PAT for repo/workflow access |

### How the GitHub token is handled

The real token never enters the sandbox. It is bound to the sandbox as an
msb secret (`--secret GITHUB_TOKEN:headers=[Authorization]@github.com,...`):
the guest environment receives a placeholder, and msb substitutes the real
value host-side at the network boundary, only on egress to the allowed GitHub
hosts. Requests anywhere else see only the meaningless placeholder. The
`headers=[Authorization]` scope further restricts substitution to the
`Authorization` header — the only header `git`, `gh`, and the GitHub APIs use
to carry the token. A placeholder in any other header is never substituted:
on an allowed host it is forwarded unchanged (so a reflecting upstream can
only echo the meaningless placeholder back, closing a reflected-header
exfiltration path); anywhere else it triggers the secret's violation policy
(block-and-log by default). The llama.cpp server host is additionally listed
as a passthrough destination, so a request carrying the placeholder to the AI
server is forwarded unchanged rather than blocked (the placeholder is never
substituted there).

The token *is* persisted in the **host's** `~/.bashrc` (shell-escaped). This is
required, not a leak: msb resolves `GITHUB_TOKEN@...` from the host environment
when performing the substitution, so it must be available to `msb start` after
reboots. Note the host rc therefore holds the plaintext token, protected only
by normal host file permissions.
