# claude-antigravity

[![tests](https://github.com/Vicente-Depa/claude-antigravity/actions/workflows/tests.yml/badge.svg)](https://github.com/Vicente-Depa/claude-antigravity/actions/workflows/tests.yml)
[![license: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Use your **Google AI Pro** subscription from inside **Claude Code**: Gemini subagents for Claude Code via Google's Antigravity CLI (`agy`). Adds `gemini-hydrogen`, `gemini-neon` and `gemini-carbon`. They show up in the Agent UI like the built-in subagents, run in parallel or in the background, can be resumed, and return Gemini's answer verbatim with a footer:

```
<Gemini's answer, untouched>

---
[agy · gemini-4-hydrogen-low · conv 9a9c776a-… · 7s · denied: none]
```

Also adds `/agy <message>` for direct chat, `/agy:setup`, `/agy:status`, and a `delegate-to-gemini` skill that tells Claude when to delegate and which Gemini 4 model fits each kind of task. Gemini can also apply your own Claude Code skills (`--skill`).

![Three Gemini 4 tasks running in parallel through agy-run](demo/demo.gif)

*A real run, replayed at 8x speed: three tasks in parallel, each routed to a Gemini 4 family by task type. Outputs are verbatim, except file links are shortened. Recorded with [`demo/record.sh`](demo/record.sh) and rendered with [`demo/make_gif.py`](demo/make_gif.py).*

## Install

Requires `agy` installed and signed in (run `agy` once interactively), plus `python3`.

```
/plugin marketplace add Vicente-Depa/claude-antigravity
/plugin install agy@antigravity
/agy:setup
```

Non-interactive: `claude plugin marketplace add Vicente-Depa/claude-antigravity && claude plugin install agy@antigravity`. For a local checkout, pass its folder path instead of `Vicente-Depa/claude-antigravity`; edits then take effect on `/reload-plugins`.

`/agy:setup` checks the install and sign-in, writes `~/.config/claude-antigravity/config.json` from `agy models`, pings Gemini, and offers to add the permission rule `Bash(agy-run *)` to `~/.claude/settings.json`. The subagents need that rule because a background subagent can't stop to ask for permission. If Claude Code's sandbox is on, setup also offers to add `agy-run *` to `sandbox.excludedCommands`.

## Use

- Ask Claude to delegate: *"Have Gemini summarize src/a, src/b and src/c in parallel."* The `delegate-to-gemini` skill makes Claude run `agy-run` itself in background Bash calls. That's the cheapest path: no extra Claude tokens.
- Ask for the subagents by name (*"use three gemini-hydrogen subagents"*) when you want them in the agents panel (see Cost).
- `/agy what does bin/agy-run do?` starts a thread, and the next `/agy` continues it (one thread per Claude session).
- `/agy --new <msg>` starts a fresh thread. `/agy --tier carbon <msg>` picks a tier, and the thread keeps that tier.
- `/agy:status` shows config, tiers, recent usage and a health ping.
- To continue a subagent's Gemini thread, include `conv <id>` from its footer in the next task.

## Tiers: Gemini 4 families mapped to Claude models

| Tier | Model | Claude equivalent | Use for |
|---|---|---|---|
| `hydrogen` | `gemini-4-hydrogen-low` | Haiku: cheapest, fastest | search, summaries, bulk reading, boilerplate, tests |
| `neon` | `gemini-4-neon-medium` | Sonnet: all-rounder, agy's default | review, explanations, debugging, second opinions, `/agy` chat |
| `carbon` | `gemini-4-carbon-high` | Opus/Fable: deep, slow, heaviest quota | architecture, security audits, root causes, research |

Basis: Google's model docs call Hydrogen the model for "fast, everyday coding" and Neon the default. Third-party sources rank Hydrogen as the cheapest and fastest, Neon as mid-cost and the strongest overall, and Carbon as the slow deep thinker. Reported quota weight relative to Hydrogen Low: Neon about 6-7x, Carbon High about 30x. That last figure is unofficial.

Callers pick by **task type**, not by model: `agy-run --task review` looks the task up in `task_types` in `~/.config/claude-antigravity/config.json` and uses that tier. The `delegate-to-gemini` skill tells Claude to always pass `--task`. Without one, `default_tier` (`hydrogen`) applies, and `/agy` uses the `chat` mapping (`neon`). To change the mapping, edit `tiers` or `task_types`; `/agy:setup --force` regenerates the defaults. Timeouts: Hydrogen 240s, Neon 420s, Carbon 540s (keep 570s or less: the Bash tool's limit is 600s).

## `bin/agy-run`

This script is the only thing that touches agy (Python 3 stdlib). The task arrives on stdin or via `--prompt-file`, and agy receives it over stdin as `stream-json`, so quoting and argv length never matter.

```
agy-run [--task TYPE | --tier NAME] [--skill NAME]... [--mode plan|edit] [--resume CONV_ID] [--timeout S] [--cwd DIR] [--prompt-file F] < task
agy-run --setup [--force] | --status
```

Errors are a single stdout line (after any partial answer, on timeout), `agy-run: error: …`, with a non-zero exit code: 3 = agy missing, 4 = not signed in, 5 = quota, 6 = timeout, 7 = denied action ended the turn with no answer, 2 = usage/config, 1 = other. The usage log (`usage.jsonl`) records timestamp, tier, model, mode, seconds and status, and never prompt contents.

## Security model

Gemini runs an agent with a shell on your machine and reads untrusted repo content, so a prompt-injected file could try to make it read your credentials and send them out. Tested facts that shaped the design:

- **agy's own controls are not a boundary.** `read_file(...)` deny rules and `--sandbox` blocked a shell `cat` of a denied file in some runs and not others (it leaked 1 run in 3). agy's shell **has network access** (`curl` reached google.com in 3 of 3 runs).
- So `agy-run` starts the unmodified `agy` inside a **private mount namespace** (util-linux `unshare -rm`, no root):
  - **Every mode:** credential locations are hidden at the OS level. That covers `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.config/gh`, `~/.config/gcloud`, `~/.docker`, `~/.kube`, `~/.netrc`, browser profiles, `~/.claude/.credentials.json`, `~/.claude/projects` and more (`secret_paths` in the config). Secret-looking files anywhere in the project are hidden too (`.env*` except `.env.example`, `*.pem`, `*.key`, `id_*`, `credentials.json`). The scan covers the whole tree except `.git` and `node_modules`, and refuses to run rather than truncate past `scan_limit` files.
  - **Plan mode (default):** `$HOME` and the project are mounted **read-only**. Only `~/.gemini`, agy's own state, stays writable.
  - **Edit mode (opt-in):** only the project becomes writable. The rest of `$HOME` stays read-only, so not even an edit run can touch `~/.bashrc`.
  - **Escape hatches closed, every mode:** the Docker/Podman/containerd/libvirt sockets (root-equivalent) are hidden. So is `/run/user/<uid>` (session bus, gpg-agent, ssh-agent, systemd), and so are the X11/Wayland sockets (keystroke injection). Mounts under `/mnt` and `/media`, such as **your Windows drives under WSL**, are read-only. Under WSL, Docker Desktop's sockets in `/mnt/wsl` are hidden, but `resolv.conf` stays reachable so DNS keeps working.
  - **Locked mounts:** after setting up the mounts, agy is started in a nested, unprivileged namespace as your own uid. It can't `umount` or remount anything to undo them; a test tries both.
  - agy gets its **own process namespace** with a private `/proc`, so it can't read other processes' environment or command lines.
  - The footer says `isolation: off` when this isn't available (macOS, containers without user namespaces). Set `"isolation": "required"` to refuse to run without it.
- **Clean environment:** variables that look like credentials (`*TOKEN*`, `*API_KEY*`, `*SECRET*`, `*PASSWORD*`, `*AUTH*`, `SSH_AUTH_SOCK`, `DBUS_SESSION_BUS_ADDRESS`, `DISPLAY`, `DOCKER_HOST`, …) are not passed to agy, so `env` shows nothing useful and the ssh-agent and keyring aren't reachable. agy's own `GEMINI_*`, `GOOGLE_*` and `AGY_*` pass through. Only agy's documented auth variables pass by name (`GEMINI_API_KEY`, `AGY_ADC_AUTH`, `GOOGLE_APPLICATION_CREDENTIALS`, `GOOGLE_CLOUD_PROJECT`). Values that look like tokens or URLs with embedded credentials are dropped too, including a proxy URL with a password. If your agy keeps its login in the OS keyring, or you need an authenticated proxy, and it stops working, that's the cause.
- **No home-wide runs:** `--cwd` refuses your home directory and its ancestors, such as `/`.
- **`~/.gemini` must stay writable** (agy writes logs there and refreshes its token; tested), so a shell inside agy could still plant agy config there. Its file tools are denied writes there, but the real fix is agy's built-in protection: keep agy updated.
- agy's deny rules are still passed as a second layer: `read_file` for secrets, plus write and command rules in plan mode.
- **Edit mode is opt-in** (`"allow_edit_mode": true`), because the `Bash(agy-run *)` allow rule means no Claude permission prompt for those changes.
- **Relay subagents are fenced.** A plugin `PreToolUse` hook lets the `gemini-*` subagents run only one well-formed `agy-run` heredoc. If Gemini's answer injects a second command, it's denied. A task whose text repeats the heredoc delimiter is also denied, since that would end the heredoc early and run the rest as shell.
- `--prompt-file` refuses credential paths, so the allow rule can't be used to ship a key to Gemini.

What stays open: **network.** That includes the internet and services listening on localhost (dev servers, databases, a Docker daemon exposed over TCP); agy needs the network, so there's no network namespace. `/tmp` is writable. Under `~/.gemini`, existing config entries (`settings.json`, `hooks.json`, plugins, …) are pinned read-only, and if a run creates a new one, the footer shows a WARNING naming it (agy-run never edits `~/.gemini` for you). Abstract unix sockets live in the network namespace, so they stay reachable too; isolating them needs a user-mode network stack (`pasta`/`slirp4netns`), which this plugin doesn't require. The config-change WARNING is best effort: it compares each entry's metadata, not every directory a symlinked entry passes through, and it is skipped if agy-run itself crashes unexpectedly. Anything Gemini *can* read (the project, minus hidden secrets) may leave the machine, through Google or through the shell. Run it only on code you're fine sending to Google. Keep agy updated (`agy update`): 1.5.24 fixed built-in protections for `.env`, `.git` and `~/.gemini`.

## Terms of service rules (Antigravity Additional Terms §6)

- The plugin only ever invokes the official, unmodified `agy` binary. It never reads anything under `~/.gemini`, never touches OAuth tokens, and never calls Google endpoints.
- agy runs its own agent loop: each call sends a whole task and takes back agy's final answer. It is not used as a raw completion endpoint.
- One account only: whatever `agy` is signed in as. No pooling.

## Using your Claude Code skills from Gemini

`agy-run --skill <name>` (also `plugin:name` or a folder path; repeatable) tells agy to read that skill's `SKILL.md` and follow it, running its bundled scripts and reading its references from the skill's own folder. Nothing is copied or installed into agy. Skills are looked up in a fixed order, so a repo can't shadow one of your skills: `~/.claude/skills` (including synced skills), then installed plugins, then the repo's `.claude/skills`.

Example: a parallel HCI audit of a project:

```
agy-run --task review --cwd ~/projects/app --skill evaluacion-usabilidad-hci <<< "Heuristic inspection of the web screens only."
agy-run --task review --cwd ~/projects/app --skill evaluacion-usabilidad-hci <<< "Accessibility only (contrast, touch targets, alt text)."
```

Or ask Claude: *"Audit ~/projects/app with the evaluacion-usabilidad-hci skill using gemini-neon subagents in parallel, one per area."* Works with `/agy --skill <name> <msg>` too.

Limits: only the skill's text, scripts and references carry over. Plugins whose power comes from MCP connectors (Figma, Atlassian, Google Drive, …) don't work, because those connections belong to Claude's session and agy can't use them. Skills whose scripts write files need `--mode edit`.

## Cost

- **Always on:** about 510 tokens of skill and agent descriptions in every Claude session.
- **Direct path** (`agy-run` from Bash, the skill's default): 0 extra Claude tokens. Gemini's answer enters Claude's context exactly as a subagent result would.
- **Subagent path:** each `gemini-*` subagent is a Claude Haiku relay. Measured: about 9.5k context tokens per call, mostly cache-created or cache-read. That comes from Claude Code's subagent system prompt, the Bash tool definition, and context injected by your other plugins. On top of that, ~350 output tokens, plus the answer length twice (read in, then retyped verbatim as the result). Example: 14.5k Haiku tokens for a ~400-token answer. Its prompt is already minimal (`effort: low`, `maxTurns: 3`), and the rest isn't controllable from a plugin.

## Known limits

- **`--mode edit` is off by default.** Because `Bash(agy-run *)` is allow-listed, an edit-mode call would let Gemini change files without any Claude permission prompt. You enable it yourself with `"allow_edit_mode": true` in `config.json`.
- `denied_actions` is checked. agy reports `SUCCESS` even when an auto-denied action ended the turn, so the wrapper turns "denied and no answer" into exit 7 and shows the denial count in the footer otherwise.
- The `[agy · …]` footer is part of the subagent's text result. Claude Code has no API for custom per-agent metadata.
- Plugin commands are always namespaced. `/agy` works only because the skill and the plugin share the name `agy`.
- **Model codenames change.** The Gemini 4 names (Hydrogen, Neon, Carbon) come from `agy models` today. When Google renames or retires a model, run `/agy:setup --force` or edit `config.json`; no code change is needed.
- **Code leaves your machine.** Whatever Gemini reads in the working directory goes to Google under your agy account. Decide per repo, especially team or client code.
- `/agy:setup --force` saves the previous config as `config.json.bak` before regenerating it.
- Concurrency: 4 simultaneous `agy -p` processes ran without port, log or conversation clashes in testing, so there is no lock or queue. Quota is still per account.
- Tested with agy 1.5.19 and Claude Code 2.1.337 on Linux (WSL2).

## Development

```
bash tests/test_agy_run.sh      # offline: a fake agy covers errors, /agy threads, --task, --skill, isolation, env scrub, the relay hook
claude plugin validate .
demo/record.sh                  # re-record demo/run.json (real agy calls)
python3 demo/make_gif.py        # re-render demo/demo.gif (needs Pillow)
```

CI runs the offline tests on every push.
