#!/usr/bin/env bash
# Tests for bin/autopilot.sh's carry, restrict and FAIL hand-back, against a fake gh (test/fake-gh). Run: test/autopilot.test.sh
set -uo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
FAKE=$(mktemp -d); export FAKE
trap 'rm -rf "$FAKE"' EXIT
export PATH="$ROOT/test/fake-gh:$PATH" GITHUB_REPOSITORY=o/r OWNER=leo BOT=agent DRY=1 AUTOPILOT_POLL=0
OLD=1111111111111111111111111111111111111111
NEW=2222222222222222222222222222222222222222
fails=0

ap() { (cd "$FAKE" && "$ROOT/bin/autopilot.sh" "$@"); }   # from a project with no autopilot.env
check() {   # check <name> <want> <got>
  if [[ "$2" == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1"; echo "  want: $2"; echo "  got:  $3"; fails=$((fails + 1)); fi
}
has() {   # has <name> <text> <output>: the output holds the text
  if [[ "$3" == *"$2"* ]]; then echo "ok   $1"; else echo "FAIL $1"; echo "  want a line with: $2"; echo "  got: $3"; fails=$((fails + 1)); fi
}
comments() {   # comments <author>:<PASS|UNSURE|FAIL|handback>:<sha> ...: the PR's comments, a judge card or a hand-back each
  local c b out=()
  for c in "$@"; do
    if [[ $(cut -d: -f2 <<<"$c") == handback ]]; then
      b=$HANDBACK   # the comment hand_back posted in the first-FAIL test, so the test follows its wording
    else
      b="<!-- agent -->
### Judge: $(cut -d: -f2 <<<"$c") · ${c##*:}
Asked    something"
    fi
    out+=("$(jq -n --arg a "${c%%:*}" --arg b "$b" '{author: {login: $a}, createdAt: "2026-12-18T05:00:00Z", body: $b}')")
  done
  printf '%s\n' "${out[@]}" | jq -s '{comments: .}' > "$FAKE/comments.json"
}
diff_of() {   # diff_of <sha> <start line> <added line>: the PR's own diff at <sha>
  printf '%s\n' "diff --git a/app.js b/app.js" "index 0000001..0000002 100644" "--- a/app.js" "+++ b/app.js" \
    "@@ -$2,3 +$2,4 @@" " const a = 1;" " const b = 2;" "$3" " const c = 3;" > "$FAKE/diff-$1"
}

echo "# carry: CARRY_PASS"
comments agent:PASS:$OLD
diff_of $OLD 10 "+const added = 4;"
diff_of $NEW 42 "+const added = 4;"   # BASE merged in above it: same change, other line numbers
out=$(CARRY_PASS=1 ap carry 7 $NEW 2>&1)
has "equal own diff: carries the PASS, prints its sha" "$OLD" "$out"
has "equal own diff: posts a PASS card on the new sha" "### Judge: PASS · $NEW" "$out"
has "equal own diff: the card says where it came from" "PASS carried from ${OLD:0:7}" "$out"
check "off by default: nothing" "" "$(ap carry 7 $NEW 2>&1)"
diff_of $NEW 42 "+const added = 5;"
check "changed own diff: the model judges" "" "$(CARRY_PASS=1 ap carry 7 $NEW 2>&1)"
diff_of $NEW 42 "+  const added = 4;"
check "whitespace-only change: the model judges" "" "$(CARRY_PASS=1 ap carry 7 $NEW 2>&1)"
diff_of $NEW 42 "+const added = 4;"
comments agent:PASS:$OLD agent:FAIL:$OLD
check "last card a FAIL: the model judges" "" "$(CARRY_PASS=1 ap carry 7 $NEW 2>&1)"
comments leo:PASS:$OLD
check "a PASS card someone else typed: the model judges" "" "$(CARRY_PASS=1 ap carry 7 $NEW 2>&1)"
comments 'agent[bot]:PASS:'$OLD
has "the app's login in its REST form counts" "$OLD" "$(CARRY_PASS=1 ap carry 7 $NEW 2>/dev/null)"
comments agent:PASS:$NEW
check "PASS already on this sha: nothing" "" "$(CARRY_PASS=1 ap carry 7 $NEW 2>&1)"
comments agent:PASS:$OLD
echo '{"statusCheckRollup":[{"workflowName":"ci","name":"test","status":"COMPLETED","conclusion":"FAILURE"}]}' > "$FAKE/checks.json"
check "the BASE merge broke a check: the model judges" "" "$(CARRY_PASS=1 ap carry 7 $NEW 2>&1)"
echo '{"statusCheckRollup":[{"workflowName":"ci","name":"test","status":"IN_PROGRESS","conclusion":null}]}' > "$FAKE/checks.json"
check "a check still running after the wait: the model judges" "" "$(CARRY_PASS=1 ap carry 7 $NEW 2>&1)"
echo '{"statusCheckRollup":[{"workflowName":"judge","name":"autopilot / judge","status":"IN_PROGRESS","conclusion":null},
  {"workflowName":"ci","name":"test","status":"COMPLETED","conclusion":"SUCCESS"}]}' > "$FAKE/checks.json"
has "green but for the judge's own run: carries" "$OLD" "$(CARRY_PASS=1 ap carry 7 $NEW 2>/dev/null)"
rm "$FAKE/checks.json"
rm "$FAKE/diff-$NEW"
check "GitHub won't give the diff: the model judges" "" "$(CARRY_PASS=1 ap carry 7 $NEW 2>/dev/null)"

echo "# restrict: TRUST_SAME_REPO_PRS"
echo o/r > "$FAKE/head-repo"
check "off, same-repo PR: restricted" true "$(ap restrict 7)"
check "on, same-repo PR: runs code" false "$(TRUST_SAME_REPO_PRS=1 ap restrict 7)"
check "on, an issue: restricted" true "$(TRUST_SAME_REPO_PRS=1 ap restrict)"
echo someone/fork > "$FAKE/head-repo"
check "on, fork PR: restricted" true "$(TRUST_SAME_REPO_PRS=1 ap restrict 7)"
echo "" > "$FAKE/head-repo"
check "on, fork deleted: restricted" true "$(TRUST_SAME_REPO_PRS=1 ap restrict 7)"
rm "$FAKE/head-repo"
check "on, lookup fails: restricted" true "$(TRUST_SAME_REPO_PRS=1 ap restrict 7 2>/dev/null)"

echo "# settle on FAIL: FIX_ALL_PRS"
SINCE=2026-12-18T00:00:00Z
echo leo/feature > "$FAKE/branch"
comments agent:FAIL:$NEW
out=$(ap settle 7 $NEW $SINCE 2>&1)
check "off: a person's PR keeps its FAIL card only" "done" "$out"
out=$(FIX_ALL_PRS=1 ap settle 7 $NEW $SINCE 2>&1)
has "on, first FAIL: back to draft" "DRY: gh pr ready 7 -R o/r --undo" "$out"
has "on, first FAIL: the worker gets the findings" "@claude fix the judge's findings in its FAIL card on ${NEW:0:7}" "$out"
HANDBACK=$(sed -n 's/^DRY: gh pr comment 7 -R o\/r --body //p' <<<"$out")
comments agent:FAIL:$OLD agent:handback:$OLD agent:FAIL:$NEW
out=$(FIX_ALL_PRS=1 ap settle 7 $NEW $SINCE 2>&1)
has "on, second FAIL after a hand-back: handed back again" "@claude fix the judge's findings" "$out"
check "on, second FAIL after a hand-back: not to the owner" "" "$(grep -F 'needs you' <<<"$out")"
comments agent:FAIL:$OLD agent:handback:$OLD agent:FAIL:$OLD agent:handback:$OLD agent:FAIL:$NEW
out=$(FIX_ALL_PRS=1 ap settle 7 $NEW $SINCE 2>&1)
has "on, third FAIL: to the owner" "needs you: the judge failed it three times" "$out"
check "on, third FAIL: no fourth hand-back" "" "$(grep -F '@claude fix' <<<"$out")"
echo claude/7-thing > "$FAKE/branch"
comments agent:FAIL:$NEW
check "on, an agent's branch: left to the judge's prompt" "done" "$(FIX_ALL_PRS=1 ap settle 7 $NEW $SINCE 2>&1)"

echo "# env exports the new settings"
out=$(ap env)
for k in TRUST_SAME_REPO_PRS CARRY_PASS FIX_ALL_PRS; do has "env: $k=0" "$k=0" "$out"; done

(( fails == 0 )) && echo "all passed" || { echo "$fails failed"; exit 1; }
