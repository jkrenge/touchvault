#!/bin/bash
set -euo pipefail
mkdir -p .build/tests
swiftc -D FIXTURE -import-objc-header Sources/Audit.h Sources/{main,Agent,Vault,Peer,Policy,Lifetime}.swift Tests/Fixture.swift -lbsm -o .build/tests/cli
cli=.build/tests/cli
codesign -f -s - --options runtime "$cli"
name="test_$$"
root="$(getconf DARWIN_USER_TEMP_DIR)tv-test"
policy="$root/policies.json"
test ! -e "$policy"
test ! -e "$root/.screen-locked"
cleanup() {
    "$cli" lock --all >/dev/null || true
    rm -f "$policy" "$root/.screen-locked"
}
trap cleanup EXIT
reject() {
    if "$@" >/dev/null 2>&1; then echo "Unexpected success: $*"; exit 1; fi
}
reject "$cli" status '../bad'
reject "$cli" unlock "$name" --ttl 25h
reject "$cli" unlock "$name" --ttl 0s
reject "$cli" run "$name" -- true
"$cli" unlock "$name" --ttl 24h
"$cli" status "$name" | grep '^unlocked'
reject "$cli" unlock "$name"
reject "$cli" run "${name}_other" -- true
"$cli" run "$name" -- python3 -c '
import os,sys
prefix = sys.argv[1].upper()
assert os.environ[prefix+"_ACCESS_KEY"] == "sample-key"
assert os.environ[prefix+"_ACCESS_KEY_SECRET"] == "sample-secret"
assert sys.argv[2] == "two words"
' "$name" "two words"
rc=0
"$cli" run "$name" -- /bin/sh -c 'exit 42' || rc=$?
test "$rc" = 42
"$cli" lock "$name"
reject "$cli" run "$name" -- true
"$cli" unlock "$name" --ttl 1s
sleep 1.3
test "$("$cli" status "$name")" = locked
reject "$cli" run "$name" -- true

test "$("$cli" --version)" = "touchvault 1.0.0"
reject "$cli" unlock "$name" --ttl 1h --ttl 2h
reject "$cli" run "$name" --once --delivery file -- true
"$cli" run "$name" --once --delivery fd -- python3 -c '
import json, os, sys
p=sys.argv[1].upper()
assert p+"_ACCESS_KEY_SECRET" not in os.environ and p+"_ACCESS_KEY" not in os.environ
with os.fdopen(int(os.environ["TOUCHVAULT_FD"])) as f:
    assert json.load(f)=={"key":"sample-key","secret":"sample-secret"}
' "$name"
reject "$cli" run "$name" -- true
"$cli" unlock "$name" | grep 'for 1h'
reject "$cli" run "$name" --once -- true
# A different executable with the same uid cannot read the cached fixture.
python3 - "$root/$name" <<'PY'
import socket,sys
with socket.socket(socket.AF_UNIX) as s:
    s.settimeout(3)
    s.connect(sys.argv[1])
    try:
        s.sendall(bytes([1]))
        assert s.recv(100) == b""
    except (ConnectionResetError, BrokenPipeError):
        pass
PY
"$cli" unlock "${name}_b" --keep-on-screen-lock --ttl 2m
test "$("$cli" status | grep -c unlocked)" = 2
touch "$root/.screen-locked"
sleep 0.5
reject "$cli" run "$name" -- true
"$cli" run "${name}_b" -- true
rm "$root/.screen-locked"
"$cli" unlock "$name" --ttl 5m
"$cli" lock --all | grep 'Locked 2'
test "$("$cli" status)" = "No active sessions."
umask 077
printf '{"%s":{"defaultTTL":"2m","maxTTL":"3m","allowKeep":false,"requireFD":true}}' "$name" > "$policy"
reject "$cli" unlock "$name" --ttl 4m
reject "$cli" unlock "$name" --keep-on-screen-lock
"$cli" unlock "$name" | grep 'for 2m'
reject "$cli" run "$name" -- true
"$cli" run "$name" --delivery fd -- true
"$cli" lock "$name"
printf '{"%s":{"onceOnly":true}}' "$name" > "$policy"
reject "$cli" unlock "$name"
reject "$cli" _serve "$name" 30 lock
"$cli" run "$name" --once -- true
printf '{"%s":{"typo":true}}' "$name" > "$policy"
reject "$cli" unlock "$name"
printf '{}' > "$policy"
chmod 666 "$policy"
reject "$cli" unlock "$name"
echo "Session, identity, delivery and policy tests passed"
