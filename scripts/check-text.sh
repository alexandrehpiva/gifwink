#!/bin/bash
# Fails when a tracked text file holds invisible Unicode, a tool signature,
# or copy-paste residue. Runs in CI and can be run locally.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

STATUS=0
FILES="$(git ls-files --cached --others --exclude-standard | grep -vE '(\.(png|icns|gif|pdf|zip|dmg)$|^scripts/check-text\.sh$)' || true)"

if [ -n "$FILES" ]; then
  # shellcheck disable=SC2086
  if echo "$FILES" | tr '\n' '\0' | xargs -0 perl -CSDA -ne '
      if (/[\x{200B}-\x{200F}\x{202A}-\x{202F}\x{2060}-\x{2064}\x{FEFF}\x{FFFC}\x{E0000}-\x{E007F}]|oai[c]ite|content[R]eference|turn0[s]earch|ppl-ai-file-[u]pload/) {
        print "$ARGV:$.: invisible Unicode or copy-paste residue\n"; $found = 1;
      }
      close ARGV if eof;
      END { exit($found ? 1 : 0); }
    '; then :; else STATUS=1; fi
fi

if git log --format=%B 2>/dev/null | grep -qiE 'generated (with|by)|c[l]aude\.com|co-authored-by'; then
  echo "commit history contains a tool signature or Co-Authored-By trailer" >&2
  STATUS=1
fi

exit "$STATUS"
