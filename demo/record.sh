#!/usr/bin/env bash
# Records a real parallel run of agy-run for the README GIF: demo/run.json (outputs + real timings).
set -u
cd "$(dirname "$0")/.."
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
run() { local i=$1 task=$2 q=$3; local s=$(date +%s.%N)
  echo "$q" | bin/agy-run --task "$task" > "$T/$i.out" 2>&1
  python3 -c 'import json,sys; print(json.dumps({"task":sys.argv[1],"q":sys.argv[2],"secs":float(sys.argv[4])-float(sys.argv[3]),"out":open(sys.argv[5]).read()}))' \
    "$task" "$q" "$s" "$(date +%s.%N)" "$T/$i.out" > "$T/$i.json"; }
run 1 search "In one sentence: which file is the only one that invokes agy in this repo?" &
run 2 review "In one sentence: biggest risk in bin/agy-run's read-only mode?" &
run 3 explain "In one sentence: how does agy-run detect a timeout?" &
wait
python3 -c 'import json,sys; print(json.dumps([json.load(open(f)) for f in sys.argv[1:]], indent=1))' "$T"/{1,2,3}.json > demo/run.json
sed -i "s#file://$PWD/##g" demo/run.json  # no local paths in the committed recording
cat demo/run.json
