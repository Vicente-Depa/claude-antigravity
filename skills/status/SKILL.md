---
name: status
description: Show the Antigravity plugin config, tier to model mapping, recent usage, and a one-line health ping.
disable-model-invocation: true
allowed-tools: Bash(${CLAUDE_PLUGIN_ROOT}/bin/agy-run *)
---

```!
"${CLAUDE_PLUGIN_ROOT}/bin/agy-run" --status 2>&1 || true
```

Show the user the status output above exactly as it appears, in a code block, and nothing else unless it contains `agy-run: error:` or a failed ping, in which case add one sentence on the fix.
