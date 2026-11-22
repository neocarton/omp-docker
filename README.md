# omp-docker

Docker setup for running [oh-my-pi](https://github.com/can1357/oh-my-pi) (`omp`, a self-hosted
coding agent) as two images:

- **`omp`** — the Pi runtime, built from `oh-my-pi/Dockerfile` (compiles the Rust
  `pi_natives` addon, the `omp_rpc` Python wheel, and bakes in the Pi source). Run it
  interactively from a project directory.
- **`omp-chat`** — Pi + [OpenACP](https://github.com/openacp), built from `src/Dockerfile`.
  A long-running Telegram bridge that drives `omp acp` (Pi's ACP server over stdio).
  OpenACP registers Pi as a *custom agent*, so no bot code is needed. Telegram works over
  long polling — no inbound port.

> **`oh-my-pi/` is an external git submodule kept for building and reference only. Do not
> edit it.** Update it with `git submodule update` (pinning the wanted commit/tag) and
> rebuild the `omp` image afterwards.

## Repository layout

```
oh-my-pi/            submodule (read-only): Pi source + base Dockerfile        → image `omp`
src/Dockerfile       OpenACP layer on top of `omp`                             → image `omp-chat`
src/config.json      OpenACP instance config (seeded into the volume on first run)
src/entrypoint.sh    omp-chat entrypoint: registers the "omp" agent, warns on missing credentials
src/agents.json      seed agents.json (custom "omp" agent entry)
build.bat            builds both images
bin/omp.bat          run interactive omp from the current project dir
bin/omp-chat.bat     run the Telegram bridge (== `omp.bat chat`)
bin/env.bat.example  env template — copy to bin/env.bat (gitignored) and fill in
data/                Pi agent home (bind-mounted as /root); agent state persists here
docs/                research notes (messaging-channel-integration.md)
```

## Prerequisites

- Docker (the base build uses BuildKit cache mounts; recent Docker Desktop/CLI is fine).
- Git access to `can1357/oh-my-pi` (SSH URL in `.gitmodules`) for the submodule.
- A model backend the agent can reach from the container, e.g. a local llama.cpp
  server on the host (the container reaches it via `host.docker.internal`).
- For `omp-chat` only: a Telegram bot token from [@BotFather](https://t.me/BotFather) and a
  Topics-enabled group chat ID (starts with `-100`).

## Build

```sh
git submodule update --init oh-my-pi
build.bat
```

`build.bat` does, in order:

```sh
# 1) pi base image — expensive first build: compiles pi-natives (Rust)
docker build -t omp oh-my-pi

# 2) Telegram bridge — cheap: inherits omp, adds Node 20 + OpenACP
docker build --build-arg PI_BASE=omp -t omp-chat -f src/Dockerfile src
```

To rebuild only one side, run the matching `docker build` line directly.

## Setup

1. Copy `bin/env.bat.example` to `bin/env.bat` (the copy is gitignored) and set:
   - `LLAMA_CPP_BASE_URL` — host model server, e.g. `http://host.docker.internal:8080/v1`.
   - `OPENAI_BASE_URL` / `OPENAI_API_KEY` — optional OpenAI-compatible provider.
   - `OPENACP_TELEGRAM_BOT_TOKEN` / `OPENACP_TELEGRAM_CHAT_ID` — needed for `omp-chat`.

   Both launchers load `bin/env.bat` and append the resulting `DOCKER_ARGS`
   (`-e KEY=VALUE …`) to `docker run`.

2. No other setup: `data/` (Pi home, `/root`) is created on first run, and the named
   `omp-chat` volume (OpenACP instance state, `/workspace/.openacp`) is created by
   `docker run` on first start.

## Run

### `omp` — interactive agent

From the directory of the project you want the agent to work in:

```bat
bin\omp.bat            :: no args → defaults to `launch` (interactive TUI)
bin\omp.bat <args>     :: any Pi CLI args, e.g. `bin\omp.bat cli`, `omp acp`, …
```

Equivalent raw Docker (any platform):

```sh
docker run --rm -it \
  -e LLAMA_CPP_BASE_URL=http://host.docker.internal:8080/v1 \
  -v /path/to/omp-docker/data:/root \
  -v /path/to/project:/workspace/project \
  -w /workspace/project \
  omp launch
```

The project is mounted under `/workspace/<project-name>` and is the container
working directory; `data/` is the persistent agent home.

### `omp-chat` — Telegram bridge

From the directory of the project the Telegram chats should work in:

```bat
bin\omp-chat.bat       :: runs in the foreground (server in-process)
```

To run it detached instead:

```sh
docker run -d --name omp-chat \
  -e OPENACP_TELEGRAM_BOT_TOKEN=123:ABC... \
  -e OPENACP_TELEGRAM_CHAT_ID=-100... \
  -e LLAMA_CPP_BASE_URL=http://host.docker.internal:8080/v1 \
  -v /path/to/omp-docker/data:/root \
  -v /path/to/project:/workspace \
  -v omp-chat:/workspace/.openacp \
  omp-chat
```

Then message the bot in the Telegram group; the entrypoint has already registered the
`omp` agent (command `omp acp`) in `/workspace/.openacp/agents.json`, seeding
`PI_ROOT` and `LLAMA_CPP_BASE_URL` into its per-agent env.

Notes:

- Missing Telegram credentials produce a warning at startup but the server still runs.
- Port `21420` is OpenACP's local REST API / web UI (loopback by default); publish or
  port-map it only if you want to reach the UI from the host.
- Agent subprocesses get a filtered environment in chat mode; to pass extra model
  env vars (e.g. OpenAI keys) into them, add them under the `env` map of the `omp`
  agent in `/workspace/.openacp/agents.json`.
- OpenACP ignores the `agents` section of `config.json` — `agents.json` is the only
  agent registry, which is why the entrypoint writes to it.
