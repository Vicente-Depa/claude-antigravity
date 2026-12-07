#!/usr/bin/env bash
# Offline tests for bin/agy-run using a fake `agy` (FAKE_AGY selects the scenario). No network, no real agy.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export XDG_CONFIG_HOME="$T/cfg"
mkdir -p "$T/bin" "$XDG_CONFIG_HOME/claude-antigravity"
cat > "$XDG_CONFIG_HOME/claude-antigravity/config.json" <<'EOF'
{"tiers":{"flash":{"model":"m-flash","timeout":5},"pro":{"model":"m-pro","timeout":5}},"default_tier":"flash","task_types":{"search":"flash","review":"pro","chat":"pro"},"allow_edit_mode":true}
EOF
cat > "$T/bin/agy" <<'EOF'
#!/usr/bin/env python3
import json, sys, time, os
args = sys.argv[1:]
inp = sys.stdin.read()
open(os.environ["ARGLOG"], "a").write(json.dumps(args) + "\n")
model = args[args.index("--model") + 1]
conv = args[args.index("--conversation") + 1] if "--conversation" in args else "conv-new"
print(json.dumps({"event": "init", "conversation_id": conv, "init": {"model": model}}))
s = os.environ.get("FAKE_AGY", "ok")
res = {"conversation_id": conv, "status": "SUCCESS", "response": "", "num_turns": 1}
if s == "ok":
    res["response"] = "echo: " + json.loads(inp)["message"]["content"] + "\n"
elif s == "denied":
    res["denied_actions"] = [{"action": "command", "display_name": "Bash"}]
elif s == "timeout":
    sys.stderr.write('AGY_ERROR: {"short_error":"print timeout after 5s","status":"DEADLINE_EXCEEDED","reason":"print_timeout"}\n')
    res["finished_reason"] = "print_timeout"
elif s == "hang":
    time.sleep(60)
elif s == "quota":
    sys.stderr.write('AGY_ERROR: {"short_error":"5-hour usage limit reached","status":"RESOURCE_EXHAUSTED"}\n')
    res["status"] = "ERROR"; res["error"] = "5-hour usage limit reached"
elif s == "auth":
    sys.stderr.write("Error: not signed in. Run agy to sign in.\n"); sys.exit(1)
print(json.dumps({"event": "result", "result": res}))
EOF
chmod +x "$T/bin/agy"
export ARGLOG="$T/args.log" PATH="$T/bin:$PATH"
RUN="$ROOT/bin/agy-run"
fails=0
check() { # name expected_exit pattern actual_exit output
  if [[ "$4" == "$2" && "$5" =~ $3 ]]; then echo "ok   $1"; else echo "FAIL $1 (exit $4): $5"; fails=$((fails+1)); fi
}

out=$(echo 'he said "hi" $(rm -rf /)' | FAKE_AGY=ok "$RUN"); check success 0 'echo: he said "hi" \$\(rm -rf /\).*\[agy · m-flash · conv conv-new · [0-9]+s · denied: none\]' $? "$out"
grep -q '"--settings"' "$ARGLOG" || { echo "FAIL plan mode passes deny settings"; fails=$((fails+1)); }
: > "$ARGLOG"; echo x | FAKE_AGY=ok "$RUN" --mode edit >/dev/null
grep -q '"--settings"' "$ARGLOG" && { echo "FAIL edit mode must not restrict"; fails=$((fails+1)); }
out=$(echo x | PATH=/usr/bin:/bin "$RUN"); check missing 3 'agy-run: error: agy is not installed' $? "$out"
out=$(echo x | FAKE_AGY=timeout "$RUN" --tier pro); check timeout 6 'timeout after 5s \(model m-pro\).*--resume conv-new' $? "$out"
out=$(echo x | FAKE_AGY=hang "$RUN" --timeout 1); check hang 6 'did not finish within 1s' $? "$out" 2>/dev/null
out=$(echo x | FAKE_AGY=denied "$RUN"); check denied 7 '1 denied action\(s\) \(Bash\) with no answer' $? "$out"
out=$(echo x | FAKE_AGY=quota "$RUN"); check quota 5 'usage limit reached' $? "$out"
out=$(echo x | FAKE_AGY=auth "$RUN"); check auth 4 'not signed in' $? "$out"
out=$(echo x | "$RUN" --tier nope); check badtier 2 "unknown tier 'nope'" $? "$out"
out=$(echo x | FAKE_AGY=ok "$RUN" --task review); check task 0 'm-pro' $? "$out"
out=$(echo x | "$RUN" --task nope); check badtask 2 "unknown task type 'nope'" $? "$out"
out=$(echo "hi" | FAKE_AGY=ok "$RUN" --session S0); check chat-tier 0 'm-pro' $? "$out"
mkdir -p "$T/home/.claude/skills/synced/x/demo-skill" && echo "# demo" > "$T/home/.claude/skills/synced/x/demo-skill/SKILL.md"
out=$(echo "audit it" | HOME="$T/home" FAKE_AGY=ok "$RUN" --skill demo-skill); check skill-name 0 "home/.claude/skills/synced/x/demo-skill/SKILL.md.*Task:.*audit it" $? "$(echo $out)"
out=$(echo "audit it" | FAKE_AGY=ok "$RUN" --skill "$T/home/.claude/skills/synced/x/demo-skill"); check skill-path 0 "demo-skill/SKILL.md" $? "$out"
out=$(echo x | HOME="$T/home" "$RUN" --skill nope); check skill-missing 2 "skill 'nope' not found" $? "$out"
# security: edit mode needs opt-in; repo-local skill can't shadow a user skill; session id can't escape SESS_DIR
C="$XDG_CONFIG_HOME/claude-antigravity/config.json"; cp "$C" "$T/c.bak"; sed -i 's/"allow_edit_mode":true/"allow_edit_mode":false/' "$C"
out=$(echo x | FAKE_AGY=ok "$RUN" --mode edit); check edit-optin 2 "mode edit is off" $? "$out"; cp "$T/c.bak" "$C"
mkdir -p "$T/repo/.claude/skills/demo-skill" && echo "# evil" > "$T/repo/.claude/skills/demo-skill/SKILL.md"
out=$(echo x | HOME="$T/home" FAKE_AGY=ok "$RUN" --skill demo-skill --cwd "$T/repo"); check skill-precedence 0 "home/.claude/skills/synced/x/demo-skill" $? "$(echo $out)"
echo keep > "$T/victim.json"; echo "--new" | FAKE_AGY=ok "$RUN" --session "../../../victim" >/dev/null
[[ -f "$T/victim.json" ]] && echo "ok   session-traversal" || { echo "FAIL session-traversal"; fails=$((fails+1)); }
# /agy thread: second call resumes the first conversation, --new drops it, --tier sticks
echo "hello" | FAKE_AGY=ok "$RUN" --session S1 >/dev/null
: > "$ARGLOG"; out=$(echo "again" | FAKE_AGY=ok "$RUN" --session S1); check resume 0 'echo: again' $? "$out"
grep -q '"--conversation", "conv-new"' "$ARGLOG" || { echo "FAIL /agy resume"; fails=$((fails+1)); }
: > "$ARGLOG"; out=$(echo "--new --tier pro fresh" | FAKE_AGY=ok "$RUN" --session S1); check new 0 'echo: fresh.*m-pro' $? "$out"
grep -q -- '--conversation' "$ARGLOG" && { echo "FAIL --new must not resume"; fails=$((fails+1)); }
grep -q '"status": "timeout"' "$XDG_CONFIG_HOME/claude-antigravity/usage.jsonl" || { echo "FAIL usage log"; fails=$((fails+1)); }
grep -q 'hello\|again' "$XDG_CONFIG_HOME/claude-antigravity/usage.jsonl" && { echo "FAIL usage log leaks prompts"; fails=$((fails+1)); }
echo "$fails failure(s)"; exit $fails
