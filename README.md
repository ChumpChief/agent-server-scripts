# Agent Server Scripts

Scripts for setting up a host machine and provisioning isolated [microsandbox](https://docs.microsandbox.dev) containers that run [pi](https://github.com/earendil-works/pi-coding-agent) development agents against a local LLM.

## Architecture

```
Host Machine --(microsandbox)--> Sandboxed Dev Agent
                                    |
                                    +--> llama.cpp (external GPU server)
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

1. **Sandbox name** - unique identifier for the container
2. **AI server** - host and port of your llama.cpp server
3. **GitHub token** (optional) - classic PAT with `repo` and `workflow` scopes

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
| `LLAMA_HOST` | - | Hostname of the llama.cpp server; skips the host prompt if set |
| `LLAMA_PORT` | - | Port of the llama.cpp server; skips the port prompt if set |

The `provision` command also prompts interactively for:

| Prompt | Env override | Description |
|---|---|---|
| Sandbox name | - | Unique container name |
| llama.cpp host | `LLAMA_HOST` | Hostname of the llama.cpp server (prompted only if unset) |
| llama.cpp port | `LLAMA_PORT` | Port of the llama.cpp server (prompted only if unset) |
| GitHub token | `GITHUB_TOKEN` | Classic PAT for repo/workflow access |

### How the GitHub token is handled

The token is stored once in the **msb host secret store** under the
reference `github/pat`, via `msb secret set --value-stdin` - so it never
appears in command arguments or shell history. The default backend is the OS
credential store; on headless Linux hosts without a Secret Service daemon,
provisioning automatically enables the file backend in
`~/.microsandbox/config.json` (`secrets.store: "file"`), which keeps
owner-private (0600) unencrypted files under the msb home's `secrets/`
directory instead.

`provision` then passes a scoped secret config (`msb create --secret-conf`)
that binds `GITHUB_TOKEN` to the store reference. The durable sandbox
configuration stores only the reference - no plaintext anywhere in it - and
msb resolves the real value from the store whenever the sandbox starts,
including `msb start` after a reboot. Nothing needs to be exported in the
host's shell environment.

At request time the guest environment receives only a meaningless
placeholder. msb substitutes the real value host-side at the network
boundary, only on egress to the allowed GitHub hosts (`github.com`,
`api.github.com`, `*.githubusercontent.com`). Requests anywhere else see
only the placeholder. The secret config restricts substitution to the
`Authorization` header - the only header `git`, `gh`, and the GitHub APIs
use to carry the token. A placeholder in any other header is never
substituted: on an allowed host it is forwarded unchanged (so a reflecting
upstream can only echo the meaningless placeholder back, closing a
reflected-header exfiltration path); anywhere else it triggers the secret's
violation policy (block-and-log by default). The llama.cpp server host is
additionally listed as a passthrough destination, so a request carrying the
placeholder to the AI server is forwarded unchanged rather than blocked (the
placeholder is never substituted there).

To rotate the token later:

```bash
printf '%s' "$NEW_TOKEN" | msb secret set github/pat --value-stdin
msb restart <sandbox>   # pick up the rotated value
```
