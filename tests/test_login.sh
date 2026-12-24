#!/bin/sh
# Nothing may be sent before the login has finished, the server would discard it.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

# the server stops in the middle of the login
greeting_start='<stream:stream from="example.org" id="1"><stream:features/>'
greeting_end=${default_greeting#*</stream:features>}

export XMPP_SOCKET_LOOP="$work/loop" XMPP_SOCKET_CTRL="$work/ctrl" XMPP_SOCKET_REPLY="$work/reply"

has_exited() {
	[ ! -e "$XMPP_SOCKET_LOOP" ]
}

# starts --connect in the background and waits until it waits for the server
start_connect() {
	printf '%s' "$greeting_start" > "$work/greeting"
	rm -f "$work/sent" "$work/eval"
	# without timeout, we need the pid of the client
	# shellcheck disable=SC2086 # TEST_SHELL may contain arguments
	$TEST_SHELL "$src_dir/app/xmpp.sh" --connect --jid bot@example.org --pass c2VjcmV0 \
		--ncat "sh '$tests_dir/fake_server.sh' '$work'" > "$work/eval" 2> "$work/stderr" &
	connect_pid=$!
	wait_for sent_contains '</auth>' || fail "didn't start the login"
}

start_connect
xmpp --msg a@example.org "early" &
msg_pid=$!
sleep 0.5
assert_not_contains "sends no message during login" "early" "$(sent)"
assert_eq "--connect waits for the login" "" "$(cat "$work/eval")"
inject "$greeting_end"
wait "$connect_pid"
assert_eq "--connect succeeds" 0 $?
assert_contains "--connect prints the fifos" "XMPP_SOCKET_LOOP=\"$work/loop\"" "$(cat "$work/eval")"
wait "$msg_pid"
assert_eq "--msg succeeds" 0 $?
wait_for sent_contains '</message>'
assert_contains "sends the message after the login" '<body>early</body>' "$(sent | sed 's/.*<presence\/>//')"
assert_eq "still works afterwards" 0 "$(xmpp --msg-count)"
xmpp --disconnect
wait_for has_exited || fail "did not disconnect"

start_connect
xmpp --msg a@example.org "early" > /dev/null 2>&1 &
msg_pid=$!
sleep 0.5
inject '<failure><not-authorized/></failure>'
wait "$connect_pid"
assert_eq "--connect fails if the login fails" 4 $?
assert_eq "--connect prints no fifos if the login fails" "" "$(cat "$work/eval")"
assert_contains "--connect reports the reason" "authentication failed" "$(cat "$work/stderr")"
wait "$msg_pid"
assert_eq "--msg fails if the login fails" 4 $?
wait_for has_exited || fail "did not exit after a failed login"

start_connect
lose_connection
wait "$connect_pid"
assert_eq "--connect fails if the connection is lost" 4 $?
wait_for has_exited || fail "did not exit after a lost connection"

start_connect
kill "$connect_pid"
wait_for has_exited
has_exited
assert_eq "exits if --connect is killed" 0 $?

# the simple version enters control mode regularly
cp -R "$src_dir" "$work/src"
cat > "$work/src/simple/client.sh" <<'END'
jid=bot@example.org
login_pass=c2VjcmV0
control_mode_every=1
xmpp_control_mode() { set_status "periodic"; }
. "$(dirname "$0")/xmpp_simple.sh"
END
printf '%s' "$greeting_start" > "$work/greeting"
rm -f "$work/sent"
export ncat="sh '$tests_dir/fake_server.sh' '$work'"
# shellcheck disable=SC2086 # TEST_SHELL may contain arguments
timeout 20 $TEST_SHELL "$work/src/simple/client.sh" > /dev/null 2>&1 &
client=$!
wait_for sent_contains '</auth>' || fail "simple version didn't start the login"
sleep 2.5
assert_not_contains "simple version sends no status during login" "periodic" "$(sent)"
inject "$greeting_end"
wait_for sent_contains '</status>'
assert_contains "simple version sends the status after the login" 'periodic' "$(sent | sed 's/.*<presence\/>//')"
kill "$client"

finish
