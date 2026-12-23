#!/bin/sh
# The simple version: login, receive and reply.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

export TMPDIR="$work/tmp"
mkdir "$TMPDIR"
printf '%s' "$default_greeting" > "$work/greeting"

export ncat="sh '$tests_dir/fake_server.sh' '$work'"
# scripts which use the simple version have to be next to it
cp -R "$src_dir" "$work/src"
cat > "$work/src/simple/client.sh" <<'END'
jid=bot@example.org
login_pass=c2VjcmV0
control_mode_every=1
message_received() { send_msg "$1" "echo $2"; }
xmpp_control_mode() { set_status "periodic"; }
. "$(dirname "$0")/xmpp_simple.sh"
END
# shellcheck disable=SC2086 # TEST_SHELL may contain arguments
timeout 20 $TEST_SHELL "$work/src/simple/client.sh" > /dev/null 2>&1 &
client=$!

wait_for sent_contains '<presence/>' || fail "login did not finish"
inject '<message from="a@example.org"><body>hi</body></message>'
wait_for sent_contains '</message>'
assert_contains "replies" '<message to="a@example.org" type="chat"><body>echo hi</body>' "$(sent)"
wait_for sent_contains '</status>'
assert_contains "enters control mode periodically" '<status>periodic</status>' "$(sent)"
assert_eq "leaves no temporary files" "" "$(ls "$TMPDIR")"

kill "$client"
finish
