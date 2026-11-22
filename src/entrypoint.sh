#!/bin/sh
# omp-chat entrypoint — prepares the OpenACP instance dirs, warns if
# Telegram credentials are missing, registers the custom "omp" agent, then
# hands off to the CMD (default
# `openacp --dir /workspace --foreground`: server in the foreground so the
# container runtime owns its lifetime, instance root pinned to
# /workspace/.openacp so the agent workspace is /workspace (the project);
# `openacp start` would fork a daemon and attempt a systemd auto-start
# install, which has no place in a container).
set -eu

# Ensure the instance root, pi agent home, and default agent workspace exist.
mkdir -p /workspace/.openacp /workspace /root

if [ -z "${OPENACP_TELEGRAM_BOT_TOKEN:-}" ] || [ -z "${OPENACP_TELEGRAM_CHAT_ID:-}" ]; then
  echo "[omp-chat] WARNING: OPENACP_TELEGRAM_BOT_TOKEN and/or OPENACP_TELEGRAM_CHAT_ID are not set." >&2
  echo "[omp-chat]           Get a bot token from @BotFather and your Topics-enabled group's chat" >&2
  echo "[omp-chat]           ID (starts with -100), then pass them with -e, or edit" >&2
  echo "[omp-chat]           /workspace/.openacp/config.json under channels.telegram." >&2
fi

# Register the custom "omp" agent (command: omp acp) in agents.json when
# absent. OpenACP only reads agents from <root>/agents.json — the
# config.json "agents" section is silently ignored — and agent subprocesses
# get a filtered environment (PATH/HOME/LANG/GIT_*/... whitelist; the
# workspace.security.envWhitelist config exists but is not wired in
# 2026.518.x). The per-agent "env" map in agents.json is the only channel
# for extra vars. Two vars must be copied here:
# - PI_ROOT: the /usr/local/bin/omp shim locates the pi source via $PI_ROOT
#   (image ENV, e.g. /pi). It is NOT in OpenACP's whitelist, so without it
#   the shim falls back to /work/pi, does not exist, and exits 127 — the ACP
#   `initialize` handshake then never answers and the Telegram adapter stays
#   stuck on "still setting up" forever.
# - LLAMA_CPP_BASE_URL: points Pi's implicit llama.cpp provider at the
#   host's server (from inside the container 127.0.0.1 is the container
#   itself).
node - <<'EOF'
const fs = require("fs");
const p = "/workspace/.openacp/agents.json";
let data = { version: 1, installed: {} };
try { data = JSON.parse(fs.readFileSync(p, "utf8")); } catch {}
if (!data.installed || typeof data.installed !== "object") data.installed = {};
let changed = false;
if (!data.installed.omp) {
  data.installed.omp = {
    registryId: null,
    name: "omp",
    version: "unknown",
    distribution: "custom",
    command: "omp",
    args: ["acp"],
    env: {},
    installedAt: new Date().toISOString(),
    binaryPath: null
  };
  changed = true;
}
// The shim resolves $PI_ROOT to find the pi source; the image sets
// ENV PI_ROOT=/pi, but probe known locations too so a rebuilt base
// without the var still works. Only pass a path that actually exists —
// a wrong value makes the shim exit 127 and the ACP handshake hang.
const findPiRoot = () => {
  for (const c of [process.env.PI_ROOT, "/pi", "/work/pi"].filter(Boolean)) {
    try { if (fs.statSync(c + "/packages/coding-agent").isDirectory()) return c; } catch {}
  }
  return null;
};
const piRoot = findPiRoot();
if (piRoot && data.installed.omp.env?.PI_ROOT !== piRoot) {
  data.installed.omp.env = { ...(data.installed.omp.env || {}), PI_ROOT: piRoot };
  changed = true;
}
const env = process.env.LLAMA_CPP_BASE_URL;
if (env && data.installed.omp.env?.LLAMA_CPP_BASE_URL !== env) {
  data.installed.omp.env = { ...(data.installed.omp.env || {}), LLAMA_CPP_BASE_URL: env };
  changed = true;
}
if (changed) {
  fs.writeFileSync(p, JSON.stringify(data, null, 2));
  console.log('[omp-chat] agent "omp" registered in ' + p);
}
EOF

exec "$@"
