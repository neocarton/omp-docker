# syntax=docker/dockerfile:1.7
###############################################################################
# omp-chat — Pi + OpenACP Telegram bridge
#
# Inherits the Oh My Pi runtime image (built from oh-my-pi/Dockerfile, tag
# `omp` by default) and layers OpenACP on top. OpenACP is a self-hosted bridge
# that drives ACP agents from a chat platform; here it registers Pi as a
# *custom agent* — it spawns `omp acp` (Pi's ACP server over stdio) directly,
# so no bot code is needed for Telegram.
#
# Everything pi-side (the `omp` shim, pi_natives addon, omp_rpc wheel, Bun,
# Rustup launcher) comes from ${PI_BASE}; this file only adds Node.js (the
# OpenACP runtime) + the OpenACP CLI + the instance config.
#
# Build (the pi base must exist first — see build.bat):
#     docker build --build-arg PI_BASE=omp -t omp-chat -f src/Dockerfile src
#
# Run (long-running Telegram service — egress only, no inbound port needed):
#     docker run -d --name omp-chat \
#       -e OPENACP_TELEGRAM_BOT_TOKEN=123:ABC... -e OPENACP_TELEGRAM_CHAT_ID=-100... \
#       -e LLAMA_CPP_BASE_URL=http://host.docker.internal:8080 \
#       -v omp-chat:/workspace/.openacp \
#       -v <omp-docker>/data:/root \
#       -v <your-project>:/workspace \
#       omp-chat
###############################################################################

# Base pi image produced by oh-my-pi/Dockerfile. Override to retarget.
ARG PI_BASE=omp
FROM ${PI_BASE}

############################
# 1) Node.js 20 — OpenACP runtime
############################
# The base is Debian bookworm with Bun. OpenACP requires Node 20+; install it
# via the NodeSource apt repo (keeps node + npm tooling in place).
RUN apt-get update \
    && apt-get install -y --no-install-recommends curl ca-certificates \
    && curl -fsSL https://deb.nodesource.com/setup_20.x -o /tmp/node-setup.sh \
    && bash /tmp/node-setup.sh \
    && rm -f /tmp/node-setup.sh \
    && apt-get install -y --no-install-recommends nodejs \
    && rm -rf /var/lib/apt/lists/* \
    && node --version && npm --version

############################
# 2) OpenACP CLI (global npm install -> `openacp` on PATH)
############################
RUN npm install -g @openacp/cli && openacp --version

############################
# 3) OpenACP instance — config + persistent state
############################
# Instance root = /workspace/.openacp (the named volume). OpenACP derives the
# agent workspace as dirname(dirname(configPath)) — the config must live at
# <workspace>/.openacp for agents to work in /workspace (the project bind
# mount). The shipped config.json seeds a fresh volume on first `docker run
# -v`. Telegram credentials are NOT baked in: they arrive at runtime via env
# (see below); OpenACP persists them into the telegram plugin settings inside
# this volume on first apply. The entrypoint registers the custom "omp" agent
# in agents.json (OpenACP ignores config.json's "agents" section).
WORKDIR /workspace
RUN mkdir -p /workspace/.openacp
COPY config.json /workspace/.openacp/config.json
COPY entrypoint.sh /usr/local/bin/omp-chat-entrypoint
RUN chmod +x /usr/local/bin/omp-chat-entrypoint

# Local REST API / web UI (loopback by default). Expose to reach the UI;
# Telegram itself needs no inbound port (long polling).
EXPOSE 21420

# Canonical persistent state: the OpenACP instance dir, nested under the
# project mount. Pi's agent home (/root) and the project (/workspace) are
# bind-mounted at run time (see README).
VOLUME ["/workspace/.openacp"]

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/omp-chat-entrypoint"]
# --dir /workspace pins the instance root to /workspace/.openacp (and the
# agent workspace to /workspace); without it, root auto-detection can wander
# into stale registry state under /root (the pi-home bind mount).
# --foreground runs the server in-process.
# Do NOT use `openacp start`: it ignores --foreground, forks a daemon child,
# and on Linux tries to install a systemd user auto-start service, which
# fails in a container (`spawnSync systemctl ENOENT`).
CMD ["openacp", "--dir", "/workspace", "--foreground"]
