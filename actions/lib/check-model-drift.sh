#!/bin/sh
# Compares the model IDs in resolve-model.sh with the "Model status" table on
# Anthropic's model deprecations page, and prints what is out of date as a
# Markdown list: a tier's model that is deprecated, retired or missing from
# the table, or a newer active model in the tier's family. Prints nothing when
# everything is current. .github/workflows/model-drift.yml runs it monthly and
# turns its output into a claude-task issue for the Nightly.
#
# Usage: check-model-drift.sh <page.md>
#
# <page.md> is the Markdown version of
# https://platform.claude.com/docs/en/about-claude/model-deprecations
# (append .md to that URL). Exits 1 when the page has no readable status
# table, so a format change fails the run instead of reporting no drift.
set -eu

page=${1:?usage: check-model-drift.sh <page.md>}
dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)

tiers=""
for tier in haiku sonnet opus; do
  tiers="$tiers $tier=$("$dir/resolve-model.sh" "$tier")"
done

awk -v tiers="$tiers" '
  # [major, minor] of a claude-<family>-N[-M][-YYYYMMDD] ID as major*100+minor,
  # or -1 when it is not one of family.
  function version(id, family,    n, p, minor) {
    n = split(id, p, "-")
    if (p[1] != "claude" || p[2] != family || p[3] !~ /^[0-9]+$/) return -1
    minor = 0
    if (n >= 4 && p[4] ~ /^[0-9][0-9]?$/) minor = p[4]
    else if (n >= 4 && p[4] !~ /^[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]$/) return -1
    return p[3] * 100 + minor
  }
  function trim(s) { gsub(/^[ \t`]+|[ \t`]+$/, "", s); return s }

  /^## / { in_status = ($0 ~ /^##[ \t]+Model status[ \t]*$/); if (in_status) seen_heading = 1; next }
  in_status && /^\|/ {
    split($0, c, "|")
    id = trim(c[2]); state = trim(c[3])
    if (id == "" || id ~ /^:?-+:?$/ || id == "API model name") next
    if (state !~ /^(Active|Legacy|Deprecated|Retired)$/) { bad = state; next }
    ids[++rows] = id; st[id] = state; retires[id] = trim(c[5])
    next
  }
  # Deprecation history rows: | date | `deprecated-id` | `replacement-id` |
  /^\|[^|]*\|[ \t]*`[^`]+`[ \t]*\|[ \t]*`[^`]+`[ \t]*\|[ \t]*$/ {
    split($0, c, "|"); replacement[trim(c[3])] = trim(c[4])
  }

  END {
    if (!seen_heading) { print "no \"## Model status\" heading on the page" > "/dev/stderr"; exit 1 }
    if (bad != "") { print "unknown model state \"" bad "\" on the page" > "/dev/stderr"; exit 1 }
    if (rows == 0) { print "the Model status table has no rows" > "/dev/stderr"; exit 1 }

    n = split(tiers, t, " ")
    for (i = 1; i <= n; i++) {
      split(t[i], kv, "="); family = kv[1]; current = kv[2]
      instead = (current in replacement) ? " Anthropic recommends `" replacement[current] "` instead." : ""
      if (!(current in st))
        print "- The `" family "` tier uses `" current "`, which is not on the model status table, so it is probably retired."
      else if (st[current] == "Retired")
        print "- The `" family "` tier uses `" current "`, which is retired (since " retires[current] "). Runs on that tier fail." instead
      else if (st[current] == "Deprecated")
        print "- The `" family "` tier uses `" current "`, which is deprecated and retires " retires[current] "." instead

      mine = version(current, family)
      for (r = 1; r <= rows; r++) {
        v = version(ids[r], family)
        if (v > mine && st[ids[r]] == "Active")
          print "- `" ids[r] "` is an active " family " model newer than `" current "`, which the `" family "` tier uses now."
      }
    }
  }
' "$page"
