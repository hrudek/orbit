#!/usr/bin/env bash
# Reports the extended tests on main in one issue labeled `extended-tests`: a failure opens it, or comments on the
# open one, with the run and the failing steps; a later passing run closes it. Needs GH_TOKEN (issues: write,
# actions: read), GH_REPO, RUN_ID, RUN_URL, SHA and RESULT (the extended job's result).
set -euo pipefail
: "${GH_REPO:?}" "${RUN_ID:?}" "${RUN_URL:?}" "${SHA:?}" "${RESULT:?}"
label=extended-tests
open=$(gh issue list --label "$label" --state open --limit 1 --json number --jq '.[0].number // empty')

if [[ "$RESULT" == success ]]; then
  if [[ -n "$open" ]]; then
    gh issue close "$open" --comment "Passing again on ${SHA:0:7}: $RUN_URL"
    echo "Closed #$open"
  fi
  exit 0
fi

# Each failed job with its failed steps, e.g. `Extended simulator tests › Apple-only unit tests`.
failed=$(gh api "repos/$GH_REPO/actions/runs/$RUN_ID/jobs" --jq '
  [.jobs[] | select(.conclusion == "failure" or .conclusion == "timed_out")
   | "- \(.name) › \([.steps[] | select(.conclusion == "failure" or .conclusion == "timed_out") | .name]
       | if length == 0 then "(no step)" else join(", ") end)"] | join("\n")')
body="The extended simulator tests failed on \`${SHA:0:7}\` (result: $RESULT).

${failed:-"- (no failed step found)"}

Run, logs and screenshots: $RUN_URL

This issue closes itself when a later run on \`main\` passes."

if [[ -n "$open" ]]; then
  gh issue comment "$open" --body "$body"
  echo "Commented on #$open"
else
  gh label create "$label" --color D93F0B --description 'Extended simulator tests failed on main' 2>/dev/null || true
  gh issue create --title 'Extended simulator tests fail on main' --label "$label" --body "$body"
fi
