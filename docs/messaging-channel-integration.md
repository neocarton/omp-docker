# Integrating Pi (oh-my-pi) with messaging channels — open-source research

Date: 2026-11-18
Scope: how to drive the Pi coding agent (`omp`, vendored in `oh-my-pi/`) from
messaging platforms — Zalo, Facebook Messenger, Telegram — using open-source
components only.

## TL;DR

- Pi exposes three headless driver surfaces: **`omp --mode rpc`** (typed Python
  SDK `omp-rpc` in-repo), **`omp acp`** (Agent Client Protocol over stdio), and
  **`omp -p`** (one-shot print mode).
- The repo already contains a reference implementation of "chat channel → Pi":
  **`python/robomp`**, a FastAPI bot driving `omp --mode rpc` per task and
  writing back to GitHub. It is the architectural template for this work.
- **Telegram** is the easiest channel: a working off-the-shelf bridge,
  **OpenACP**, registers Pi as a *custom ACP agent* with zero bot code.
- **Zalo** has no official personal bot API; the de-facto open-source library is
  **`zca-js`** (unofficial, ban risk). It can be wired in as an OpenACP
  plugin-adapter or behind a home-grown robomp-style service.
- **Facebook Messenger** (official, page-based) is still supported but requires
  a Meta app + public-HTTPS webhook + App Review. Personal-account libraries
  (`pyfbchat`/`fbchat-v2`) are unofficial and fragile.

## 1. Pi-side integration surfaces

All verified against the vendored source in `oh-my-pi/`.

### 1.1 `omp --mode rpc` — recommended primary surface

Newline-delimited JSON over stdio (not JSON-RPC 2.0). Canonical contract:
`docs/rpc.md` (1800+ lines), wire types in
`packages/coding-agent/src/modes/rpc/rpc-types.ts`.

Key commands for a chat bot:

- `prompt` / `steer` / `follow_up` / `abort` / `abort_and_prompt` — send,
  interrupt, and queue messages; every accepted prompt ends with exactly one
  `prompt_result` frame.
- `open_session(sessionDir)` — bind a long-lived process to a conversation
  directory (resumes the newest session there or starts fresh); this is the
  per-chat session persistence primitive.
- `set_model`, `set_thinking_level`, `get_state`, `get_messages_page`,
  `set_event_filter`, `compact` — runtime control without re-spawning.
- Subagent surface: `set_subagent_subscription`, `steer_subagent`,
  `cancel_subagent`, `get_subagents`.
- Host tools / extension UI: the agent can call back into the bot process
  (`host_tool_call`, `extension_ui_request` — the mechanism for permission
  prompts and `ask` dialogs).

Typed Python client in-repo: **`sdk/python/omp-rpc`** (package `omp-rpc`, MIT,
Python ≥ 3.11, alpha). Wraps the whole RPC surface:

```python
from omp_rpc import RpcClient

with RpcClient(model="openrouter/anthropic/claude-sonnet-4.6") as client:
    client.on_message_update(on_stream)          # stream deltas to the channel
    turn = client.prompt_and_wait("fix the flaky test")
    print(turn.require_assistant_text())
```

`open_session(dir)` + one process per active chat thread gives persistent,
steerable sessions with streaming — exactly what a messaging bot needs.

### 1.2 `omp acp` — Agent Client Protocol server

`omp acp` (or `--mode acp`) runs Pi as an ACP server over stdio
(`docs/approval-mode.md` § ACP sessions, `packages/coding-agent/src/modes/acp/`).
Any ACP client can drive it: session lifecycle, prompts, streaming updates, and
**permission requests** as ACP `session/requestPermission` — the client decides
whether to render approval UI.

Approval posture matters: with default settings, unmatched bash commands and
destructive file operations still require a client grant. For unattended runs:

```bash
omp acp --yolo        # or --auto-approve, or --config acp-yolo.yml
```

This is the surface used by third-party bridges such as OpenACP — no custom
protocol code required on our side.

### 1.3 `omp -p` / `--mode json` — headless one-shot

`omp -p "prompt"` processes the prompt, writes the final response to stdout,
exits (`docs/cli-reference.md` § Headless / print mode). `--mode json` emits an
NDJSON event stream; `--continue` resumes the previous session.

Fits quick prototypes and cron-style jobs; no streaming to a channel, no
mid-turn steering, one process per message.

### 1.4 `/collab` — live session sharing (not the primary choice)

`docs/collab.md`: E2E-encrypted (AES-256-GCM) WebSocket rooms via a relay;
guests can prompt, interrupt, and use the Agent Hub. A bot *could* join as a
guest, but the wire protocol is internal (frames: `hello`, `prompt`, `abort`,
`agent-cmd`, `ui-response`, …), the production relay is not self-hosted, and
there is no stable public client SDK outside the browser client
(`packages/collab-web`). RPC/ACP are cleaner integration points.

### 1.5 `python/robomp` — in-repo reference implementation

`oh-my-pi/python/robomp/README.md`: a self-hosted GitHub triage bot.

Architecture worth copying for chat bots:

- **FastAPI + sqlite event queue + `WorkerPool`** — inbound webhook → dedup →
  `BEGIN IMMEDIATE` claim → worker.
- **Worker spawns `omp --mode rpc`** in a per-task git worktree with a
  persistent `session_dir`; follow-up events resume the same session
  (`--continue` against the persisted JSONL transcript).
- **Host tools as the exclusive write surface** (`host_tools.py`), audited to a
  `tool_calls` table with credential-redacted args.
- **Two-container trust boundary**: orchestrator holds no platform credentials;
  a sibling `gh-proxy` (internal-only network) holds the token, verifies
  HMAC-signed requests, and is the only egress.
- **Env scrubbing** for the agent subprocess; pre-push/pre-PR gates; crash
  recovery re-queues in-flight events.

Mapping to messaging: GitHub webhook → Telegram/Zalo/Messenger inbound event;
issue worktree → chat session dir; PR comment → chat reply.

## 2. Platform options (open source)

### 2.1 Telegram

Official Bot API: token from @BotFather, long polling or webhooks, no app
review, no public HTTPS required for polling. **Easiest channel of the three.**

Off-the-shelf bridges (reference architectures, all OSS):

| Project | Notes |
|---|---|
| [OpenACP](https://github.com/Open-ACP/OpenACP) · [docs](https://docs.openacp.ai) | Self-hosted TS bridge; Telegram/Discord/Slack; ACP-based; **custom agent = any command/args** → can spawn `omp acp` directly; session per thread, permission buttons, plugins/adapters SDK |
| [AliceLJY/tg-bridge-channel](https://github.com/AliceLJY/tg-bridge-channel) | Self-hosted bridge for Claude Code/Codex, SDK/CLI engines, multi-agent routing |
| [artickc/codex-telegram-bot](https://github.com/artickc/codex-telegram-bot) | Codex CLI from Telegram; projects, session resume, streamed diffs, 24/7 service |
| [naoufac/claude-code-telegram-bridge](https://github.com/naoufac/claude-code-telegram-bridge) | ~30 commands, live turn steering, session resume; Python stdlib only |
| [meniam/agent-bot-for-telegram](https://github.com/meniam/agent-bot-for-telegram) | Per-chat sessions, streaming drafts, MarkdownV2, inline permission buttons |
| [petrludwig-collab/Agent2Telegram](https://github.com/petrludwig-collab/Agent2Telegram) | Dependency-free Claude Code/Codex/Antigravity bridge |

DIY stack: [grammY](https://grammy.dev) (TypeScript) or [aiogram](https://github.com/aiogram/aiogram) (Python) — both mature, long-polling-first.

### 2.2 Zalo

No official personal-account bot API.

**Unofficial, personal account:** [RFS-ADRENO/zca-js](https://github.com/RFS-ADRENO/zca-js)
(MIT, JS/TS; simulates Zalo Web). Surface:

```javascript
const zalo = new Zalo();
const api = await zalo.loginQR();          // QR-code login, session persisted
api.listener.on("message", (msg) => { /* DM + group threads */ });
api.listener.start();
api.sendMessage({ msg: "…" }, threadId, ThreadType.User);
```

De-facto standard for agent integrations (2025–26):

- [caochitam/zalo-personal](https://github.com/caochitam/zalo-personal) — OpenClaw extension, QR login, no CLI needed
- [hoanghd218/hermes-zalo](https://github.com/hoanghd218/hermes-zalo) — Hermes Agent plugin, supervised zca-js Node sidecar, 149 Zalo actions
- [zylos-ai/zylos-zalo-personal](https://github.com/zylos-ai/zylos-zalo-personal) — Zylos agent component
- [elizaos-plugin-zalouser](https://pypi.org/project/elizaos-plugin-zalouser/) — PyPI; Python via `zca-cli`
- [vuongnguyenbinh/minizalo](https://github.com/vuongnguyenbinh/minizalo) — multi-account (up to 6) Electron gateway exposing local REST/WS/webhook/CLI for agents and n8n (reference for a channel *gateway*)

Python-only alternative: [Its-VrxxDev/zlapi](https://github.com/Its-VrxxDev/zlapi)
(unofficial, less active).

⚠️ `zca-js` README: "Using this API could get your account locked or banned."
Operational implication: run it on a dedicated personal account, expect breakage
when Zalo changes Web internals, and treat sessions as re-loginable state
(QR login is interactive — bootstrap it on the host, persist the session file).

**Official, business/OA account:** Zalo Open API at [open.zalo.me](https://open.zalo.me)
(webhook-based, verified business required); see
[nh4ttruong/zalo-oa-api-wrapper](https://github.com/nh4ttruong/zalo-oa-api-wrapper).
ZNS (Zalo Notification Service) is one-way push only — not chat. OA is the
compliant path if the use case is business messaging, but it is a different
product (official account, not personal chat).

### 2.3 Facebook Messenger

**Official Messenger Platform** (still current; docs and changelog updated
through Nov 2026): requires a **Facebook Page** + Meta app, **webhook on a
public HTTPS endpoint** (signature-verified), and App Review for business
messaging features. Reference OSS wrappers:

- [enginebai/PyMessager](https://github.com/enginebai/PyMessager) (608★, MIT)
- [davidchua/pymessenger](https://github.com/davidchua/pymessenger) (459★, MIT)

**Unofficial, personal account** (ToS gray zone, breaks on protocol/E2EE
changes):

- [fbchat-dev/fbchat](https://github.com/fbchat-dev/fbchat) (`pyfbchat`) — classic, stale
- [MinhHuyDev/fbchat-v2](https://github.com/MinhHuyDev/fbchat-v2) (125★, Apache-2.0) — E2EE-compatible fork
- [tulir/fbchat-asyncio](https://github.com/tulir/fbchat-asyncio) — asyncio port

Recommendation: prefer the official page-based platform; treat personal-account
libraries as best-effort.

### 2.4 Channel comparison

| | Auth model | Inbound delivery | Public HTTPS needed? | Review/approval | OSS maturity | Risk |
|---|---|---|---|---|---|---|
| Telegram | Bot token (@BotFather) | Long polling (outbound) or webhook | No (polling) | None | High (grammY, aiogram, many bridges) | Low |
| Zalo personal | QR login → session file | Outbound WS-style listener | No | None (unofficial) | Medium (`zca-js` + agent plugins) | **Account ban / breakage** |
| Zalo OA (official) | Business API key | Webhook | Yes | Business verification | Low | Compliance-bound |
| FB Messenger (official) | Page + Meta app token | Webhook | Yes | App Review | High (PyMessager, pymessenger) | Medium (policy changes) |
| FB Messenger (personal) | Session cookie (E2EE) | Polling/listener | No | None (unofficial) | Low–medium (fbchat-v2) | **ToS / breakage** |

## 3. Recommended architecture for `omp-docker`

### Option A — OpenACP + `omp acp` (recommended first step; Telegram)

Run [OpenACP](https://docs.openacp.ai) on the host; register Pi as a **custom
agent**. OpenACP's agent types include `custom` ("user-defined command and
arguments — any local tool"), and the agent only needs to implement ACP — which
`omp acp` does. Stdio passes straight through Docker:

```json
{
  "agents": {
    "omp": {
      "command": "docker",
      "args": [
        "run",
        "-v", "<omp-docker>/data:/root",
        "-v", "<workspace>:/projects/app",
        "-w", "/projects/app",
        "--rm",
        "omp",
        "acp"
      ],
      "env": { "PI_...": "..." }
    }
  }
}
```

Result with no bot code: per-thread Pi sessions, streamed tool/text output,
permission prompts rendered as chat buttons (OpenACP handles
`session/requestPermission`), model/session commands.

Zalo is not a built-in OpenACP platform, but its plugin/adapter SDK defines a
small, stable interface (`start`, `stop`, `handleIncomingMessage`,
`sendMessage`, `sendPermissionRequest`, session-thread lifecycle — see
[Building Adapters](https://docs.openacp.ai/extending/building-adapters.md)).
A **Zalo adapter wrapping `zca-js`** is a focused plugin: inbound listener →
`core.handleIncomingMessage`, outbound `OutgoingMessage` → `api.sendMessage`.
FB Messenger can follow the same adapter pattern (official page + webhook, or
`fbchat-v2`).

### Option B — home-grown robomp-pattern service (all channels, full control)

Python service with channel adapters feeding a shared core:

```
Telegram aiogram  ─┐
FB PyMessager   ──┼──> per-chat session dir ──> omp-rpc RpcClient
Zalo  zca-cli sidecar ┘        │
                               ├── prompt_and_wait / steer / abort
                               ├── on_message_update  → stream deltas to channel
                               └── extension_ui_request / host tools → chat buttons
```

- One `omp --mode rpc` process per active chat thread; `open_session(dir)` for
  persistence; serialize turns per thread (robomp's `_inflight` pattern).
- sqlite event queue + dedup + crash recovery copied from `robomp`
  (`queue.py`, `worker.py`, `db.py`).
- Channel adapters are thin: each maps platform events → core calls and core
  output → platform sends (MarkdownV2 for Telegram, text for Zalo).

Cost: real code. Benefit: identical behavior across channels, full control of
session lifecycle and approval UX, single deployment unit.

### Option C — minimal one-shot bridge

Any bot library spawning `omp -p "<message>" --continue` per chat reply.
No streaming, no steering, one process per message. Fine for a prototype only.

### Docker / operations notes

- **Egress-only channels work in-container as-is**: Telegram polling, Zalo
  `zca-js` listener.
- **Webhook channels need ingress**: add `cloudflared` (or ngrok/smee) to the
  compose file — `robomp`'s README explicitly names these for GitHub
  webhooks; the same ingress pattern applies to FB Messenger and Zalo OA.
- **Mounts**: keep `data/` → `/root` (agent home, sessions, model cache) and
  per-project workspaces → `/projects/<name>` as the current `omp.bat` does;
  OpenACP custom agents or the robomp-style service just wrap the same
  `docker run` line.
- **Approval posture**: decide per deployment — interactive permission buttons
  (OpenACP/adapter) vs. `omp acp --yolo` / RPC `--no-ui` for unattended runs.
  Yolo on a public-reachable chat channel is a live shell; restrict the bot to
  private chats/allowlisted user IDs.
- **Credential hygiene** (from robomp): the agent subprocess env is scrubbed of
  platform tokens; platform writes go through an authenticated sidecar surface;
  agent-supplied tool args are audited.

## 4. Risks

| Risk | Mitigation |
|---|---|
| Zalo personal account ban (unofficial API) | Dedicated throwaway account; persist QR session; expect re-login; treat `zca-js` updates as a dependency risk |
| Zalo Web protocol changes break `zca-js` | Pin versions; follow upstream; `minizalo`/agent plugins as early signals |
| FB Messenger policy/App Review churn (Meta deprecations ongoing) | Prefer official page path for anything durable; personal-account libs only as best-effort |
| Unattended agent with tools (`--yolo`) reachable from chat | Private-chat allowlists; host-tool sidecar with HMAC (robomp pattern); `--max-time`/budgets; no platform credentials in agent env |
| OpenACP is young | It's a bridge, not the core — fallback to Option B keeps the same ACP/RPC surfaces |

## 5. Suggested build order

1. **Telegram**: OpenACP + custom `omp acp` agent (Option A). ~1 day; validates
   the ACP surface end-to-end including permissions.
2. **Zalo**: OpenACP plugin adapter on `zca-js` (or `zca-cli` sidecar),
   dedicated account.
3. **Facebook Messenger**: official page + webhook + `PyMessager` adapter
   (Option A adapter pattern or Option B service), App Review if business
   messaging is needed.
4. **Consolidate** (optional): if all three channels are live and OpenACP's
   adapter model fits, consider moving to the robomp-pattern single service
   (Option B) for uniform session management.

## References

- In-repo: `oh-my-pi/docs/rpc.md`, `oh-my-pi/docs/cli-reference.md`,
  `oh-my-pi/docs/approval-mode.md` (§ ACP sessions),
  `oh-my-pi/docs/collab.md`, `oh-my-pi/python/robomp/README.md`,
  `oh-my-pi/sdk/python/omp-rpc/README.md`
- OpenACP: https://github.com/Open-ACP/OpenACP · https://docs.openacp.ai
  (Agents, Building Adapters, Telegram, Self-hosting, Security)
- zca-js: https://github.com/RFS-ADRENO/zca-js · https://zca-js.tdung.com
- Zalo OA: https://open.zalo.me
- FB Messenger Platform: https://developers.facebook.com/docs/messenger-platform
- Bridges: tg-bridge-channel, codex-telegram-bot, claude-code-telegram-bridge,
  agent-bot-for-telegram, Agent2Telegram (links in § 2.1)
