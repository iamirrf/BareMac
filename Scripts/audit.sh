#!/usr/bin/env bash
# Checks a built BareMac.app against the safety contract at the binary level.
#
#   Scripts/audit.sh [path/to/BareMac.app]
#
# 1. No networking frameworks are linked and no networking symbols are referenced,
#    except the opt-in update reader allowed in Scripts/audit-allowlist.txt.
# 2. The only file-removal symbols present are the ones the allowlist names
#    (Advanced mode's Empty Trash and Shredder). Anything new fails the audit.
set -euo pipefail

cd "$(dirname "$0")/.."
APP="${1:-dist/BareMac.app}"
BIN="$APP/Contents/MacOS/BareMac"
ALLOW="Scripts/audit-allowlist.txt"
[[ -f "$BIN" ]] || { echo "No binary at $BIN" >&2; exit 1; }

fail=0
allowed() { grep -qxF "$1" <(grep -v '^#' "$ALLOW" | sed '/^$/d'); }

echo "==> Linked libraries"
LIBS="$(otool -L "$BIN" | tail -n +2 | awk '{print $1}')"
echo "$LIBS" | sed 's/^/    /'
for fw in Network.framework WebKit.framework; do
  if echo "$LIBS" | grep -q "$fw"; then
    if allowed "framework:$fw"; then echo "    allowed: $fw"; else echo "FAIL: links $fw" >&2; fail=1; fi
  fi
done

echo "==> Imported symbols"
SYMS="$(nm -u "$BIN" 2>/dev/null | sed 's/^ *//' | sort -u)"
check() {
  local kind="$1" pattern="$2"
  local hits
  hits="$(echo "$SYMS" | grep -E "$pattern" || true)"
  [[ -z "$hits" ]] && return 0
  while IFS= read -r sym; do
    if allowed "$kind:$sym"; then echo "    allowed $kind: $sym"
    else echo "FAIL: unexpected $kind symbol $sym" >&2; fail=1; fi
  done <<< "$hits"
}
check network '^_(socket|connect|getaddrinfo|CFSocketCreate|CFStreamCreatePairWithSocketToHost|nw_connection_create)$'
check network 'URLSession|NSURLConnection|NWConnection'
check delete '^_(unlink|unlinkat|rmdir|removefile|remove|truncate|ftruncate)$'
check delete 'removeItem'

if [[ $fail -ne 0 ]]; then echo "==> Audit FAILED" >&2; exit 1; fi
echo "==> Audit passed"
