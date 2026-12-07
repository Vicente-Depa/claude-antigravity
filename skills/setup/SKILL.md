---
name: setup
description: Check the Antigravity CLI install and sign-in, write ~/.config/claude-antigravity/config.json from the detected models, and set up the permission rule the Gemini subagents need.
disable-model-invocation: true
allowed-tools: Bash(${CLAUDE_PLUGIN_ROOT}/bin/agy-run *) Read
---

Setup check output:

```!
"${CLAUDE_PLUGIN_ROOT}/bin/agy-run" --setup $ARGUMENTS 2>&1 || true
```

Now:

1. Show the user the output above as-is. If it contains `agy-run: error:`, explain the fix in one or two sentences and stop.
2. Tell the user the Gemini subagents call `agy-run` (the plugin puts its `bin/` on the Bash PATH) and, running in the background, cannot stop to ask for permission. They need this allow rule:
   `Bash(agy-run *)`
   For direct calls by full path the equivalent rule is `Bash(${CLAUDE_PLUGIN_ROOT}/bin/agy-run *)`, but that path changes on every plugin update, so the first rule is the one to keep.
3. Read `~/.claude/settings.json`. If `permissions.allow` already contains `Bash(agy-run *)`, say so. Otherwise ask the user whether to add it to their user settings, and only after a clear yes, add it to `permissions.allow` and keep every other setting unchanged.
4. If that file has `"sandbox": {"enabled": true ...}`, explain that agy opens a local port and writes logs under `~/.gemini`, which can fail in the sandbox, and that the fix is to add `"agy-run *"` to `sandbox.excludedCommands` (it still goes through the permission rules). Offer to add it, again only on a clear yes. If sandboxing is off, say no sandbox change is needed.
5. Finish with the tier table from the output and one line on how to use it: `/agy <message>`, or ask Claude to use the gemini-hydrogen / gemini-neon / gemini-carbon subagents.
