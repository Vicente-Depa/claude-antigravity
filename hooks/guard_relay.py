#!/usr/bin/env python3
"""PreToolUse guard: inside agy's gemini-* relay subagents, Bash may only run one agy-run call.

Gemini's answer lands in the relay's context; if it carries injected instructions, the relay
could try a second command. Also rejects a heredoc whose body repeats the delimiter line, which
would end the heredoc early and run the following lines as shell commands. Other agents: no-op.
"""
import json, re, sys

DELIM = "AGY_TASK_7f3a"
RELAY = re.compile(r"(^|:)gemini-(hydrogen|neon|carbon)$")
HEAD = re.compile(r"^agy-run(\s+--(tier|task|mode|resume|skill|cwd|timeout)\s+[A-Za-z0-9_./:~@+-]+)*\s+<<'" + DELIM + r"'\s*$")


def verdict(event):
    if not RELAY.search(event.get("agent_type") or ""):
        return None
    cmd = (event.get("tool_input") or {}).get("command", "")
    lines = cmd.rstrip("\n").split("\n")
    if len(lines) < 3 or not HEAD.match(lines[0]) or lines[-1].strip() != DELIM:
        return "Gemini relay may only run: agy-run [--tier|--task|--mode|--resume|--skill|--cwd|--timeout VALUE] <<'%s' ... %s" % (DELIM, DELIM)
    if any(l.strip() == DELIM for l in lines[1:-1]):
        return "task text contains the heredoc delimiter line %s; refusing (it would end the heredoc early)" % DELIM
    return None


if __name__ == "__main__":
    try:
        reason = verdict(json.load(sys.stdin))
    except ValueError:
        sys.exit(0)  # not our event shape; stay out of the way
    if reason:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse",
                                                 "permissionDecision": "deny", "permissionDecisionReason": reason}}))
