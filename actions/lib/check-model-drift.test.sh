#!/bin/sh
# Fixtures for actions/lib/check-model-drift.sh. Run with: sh actions/lib/check-model-drift.test.sh
set -eu

dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
script="$dir/check-model-drift.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail=0

# A trimmed copy of the deprecations page as of 2026-12-10, with one status
# row per argument ("id|state|retires").
page() {
  {
    printf '# Model deprecations\n\n## Model status\n\n'
    printf '| API model name | Current state | Deprecated | Tentative retirement date |\n'
    printf '| :---- | :---- | :---- | :---- |\n'
    for row in "$@"; do
      id=${row%%|*}; rest=${row#*|}; state=${rest%%|*}; retires=${rest#*|}
      printf '| %s | %s | N/A | %s |\n' "$id" "$state" "$retires"
    done
    printf '\n## Deprecation history\n\n'
    printf '| Retirement date | Deprecated model | Recommended replacement |\n'
    printf '| ----- | ----- | ----- |\n'
    printf '| June 1, 2027 | `claude-haiku-5-5` | `claude-haiku-6` |\n'
    printf '\n## API parameter deprecations\n\n'
    printf '| Parameter | Status | Behavior | Recommended replacement |\n'
    printf '| `temperature` | Removed | 400 | `none` |\n'
  } > "$tmp/page.md"
}

check() {
  name=$1
  expected=$2
  actual=$("$script" "$tmp/page.md" 2>&1) || actual="exit $?: $actual"
  if [ "$actual" != "$expected" ]; then
    echo "FAIL: $name"
    echo "  expected: $expected"
    echo "  actual:   $actual"
    fail=1
  else
    echo "ok: $name"
  fi
}

page 'claude-haiku-5-5|Active|x' 'claude-sonnet-5-5|Active|x' 'claude-opus-5-5|Active|x' \
  'claude-opus-5|Active|x' 'claude-haiku-4-5-20251001|Active|x' 'claude-mythos-6|Active|x' \
  'claude-sonnet-4-5-20250929|Retired|November 30, 2026'
check "current models, older and other-family rows: no drift" ""

page 'claude-haiku-5-5|Deprecated|June 1, 2027' 'claude-sonnet-5-5|Retired|May 1, 2027' 'claude-opus-5-5|Active|x'
check "deprecated and retired tiers are reported" "- The \`haiku\` tier uses \`claude-haiku-5-5\`, which is deprecated and retires June 1, 2027. Anthropic recommends \`claude-haiku-6\` instead.
- The \`sonnet\` tier uses \`claude-sonnet-5-5\`, which is retired (since May 1, 2027). Runs on that tier fail."

page 'claude-haiku-5-5|Active|x' 'claude-sonnet-5-5|Active|x'
check "a tier missing from the table is reported" "- The \`opus\` tier uses \`claude-opus-5-5\`, which is not on the model status table, so it is probably retired."

page 'claude-haiku-5-5|Active|x' 'claude-sonnet-5-5|Active|x' 'claude-opus-5-5|Active|x' 'claude-opus-6|Active|x' 'claude-sonnet-5-6-20270101|Active|x' 'claude-haiku-6|Deprecated|x'
check "newer active models are reported, a newer deprecated one is not" "- \`claude-sonnet-5-6-20270101\` is an active sonnet model newer than \`claude-sonnet-5-5\`, which the \`sonnet\` tier uses now.
- \`claude-opus-6\` is an active opus model newer than \`claude-opus-5-5\`, which the \`opus\` tier uses now."

printf '# Model deprecations\n\nMoved.\n' > "$tmp/page.md"
check "a page without the table fails" "exit 1: no \"## Model status\" heading on the page"

page 'claude-haiku-5-5|Sunset|x'
check "an unknown state fails" "exit 1: unknown model state \"Sunset\" on the page"

if [ "$fail" -ne 0 ]; then
  echo "one or more fixtures failed"
  exit 1
fi

echo "all fixtures passed"
