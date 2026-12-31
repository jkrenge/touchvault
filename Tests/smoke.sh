#!/bin/bash
set -euo pipefail
mkdir -p .build/tests
flags=(-target "${TARGET:-$(uname -m)-apple-macosx13.0}" -D FIXTURE -import-objc-header Sources/Audit.h -lbsm)
sources=(Sources/{Agent,Vault,Credential,Peer,Policy,Lifetime,Skill}.swift Tests/Fixture.swift)
swiftc "${flags[@]}" "${sources[@]}" Tests/Boundaries.swift -o .build/tests/boundaries
HOME=/nonexistent .build/tests/boundaries
swiftc "${flags[@]}" "${sources[@]}" Sources/main.swift -o .build/tests/cli
cli=.build/tests/cli
codesign -f -s - --options runtime "$cli"
name="test_$$"
root="$(getconf DARWIN_USER_TEMP_DIR)tv-tests"
policy="$root/policies.json"
test ! -e "$policy"
test ! -e "$root/.screen-locked"
cleanup() {
    "$cli" lock --all >/dev/null || true
    rm -f "$policy" "$root/.screen-locked" "$root/.hold" "$root/.hold.ready"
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

test "$("$cli" --version)" = "touchvault 1.2.0"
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
# Keep the approval gate busy, including during a one-time approval.
for mode in unlock once; do
    "$cli" unlock "$name" --ttl 1m
    "$cli" unlock "${name}_other" --ttl 1m
    touch "$root/.hold"
    if test "$mode" = unlock; then
        "$cli" unlock "${name}_pending" --ttl 1m &
    else
        "$cli" run "${name}_pending" --once -- /usr/bin/true &
    fi
    pending=$!
    for i in {1..100}; do
        test -f "$root/.hold.ready" && break
        sleep 0.05
    done
    test -f "$root/.hold.ready"
    "$cli" lock "$name" | grep "Locked $name"
    reject "$cli" run "$name" -- true
    if test "$mode" = unlock; then
        # The not-yet-listening agent is correctly reported as unconfirmed.
        reject "$cli" lock --all
    else
        grep 'once with true' "$root/.hold.ready"
        "$cli" lock --all
    fi
    reject "$cli" run "${name}_other" -- true
    rm "$root/.hold" "$root/.hold.ready"
    wait "$pending"
    "$cli" lock --all
done

# Replace the path while the old code is running. The new signature cannot
# read the old payload but must still be able to release its lease.
"$cli" unlock "$name" --ttl 1m
cp "$cli" "$cli.next"
codesign -f -s - --identifier io.github.jkrenge.touchvault.replacement --options runtime "$cli.next"
mv "$cli.next" "$cli"
"$cli" status "$name" | grep '^unlocked'
reject "$cli" run "$name" -- true
"$cli" lock "$name" | grep "Locked $name"
test "$("$cli" status "$name")" = locked

"$cli" run "${name}_large" --once --delivery fd -- python3 -c '
import os, json
with os.fdopen(int(os.environ["TOUCHVAULT_FD"])) as f:
    assert json.load(f) == dict.fromkeys(("key", "secret"), chr(1) * 4094)
'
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

rm "$policy"
# Cover both cached and one-time delivery without displaying actual values.
for type in custom token; do
    profile="${name}_$type"
    description=$("$cli" describe "$profile")
    [[ "$description" == *Locked && "$description" != *sample-* ]]
    if test "$type" = custom; then
        [[ "$description" == *CLIENT_ID* && "$description" == *CLIENT_SECRET* ]]
    else
        [[ "$description" == *DEMO_TOKEN* && "$description" != *Secret:* ]]
    fi
    for mode in once cached; do
        once=--once
        if test "$mode" = cached; then
            "$cli" unlock "$profile" --ttl 1m
            once=
            description=$("$cli" describe "$profile")
            [[ "$description" == *Unlocked && "$description" != *sample-* ]]
        fi
        for delivery in env fd; do
            CLIENT_ID=old CLIENT_SECRET=old DEMO_TOKEN=old "$cli" run "$profile" $once --delivery "$delivery" -- python3 -c '
import json, os, sys
profile, mode = sys.argv[1:]
if profile.endswith("_token"):
    fields = {"DEMO_TOKEN":"sample-token"}
    expected = {"token":"sample-token"}
else:
    fields = {"CLIENT_ID":"sample-key", "CLIENT_SECRET":"sample-secret"}
    expected = {"key":"sample-key", "secret":"sample-secret"}
assert profile.upper()+"_ACCESS_KEY" not in os.environ
assert profile.upper()+"_ACCESS_KEY_SECRET" not in os.environ
if mode=="fd":
    assert not set(fields).intersection(os.environ)
    with os.fdopen(int(os.environ["TOUCHVAULT_FD"])) as f:
        assert json.load(f)==expected
else:
    assert "TOUCHVAULT_FD" not in os.environ
    assert all(os.getenv(k)==v for k,v in fields.items())
' "$profile" "$delivery"
        done
    done
    "$cli" lock "$profile"
done
echo "Custom mapping, token and describe tests passed"
