#!/bin/sh
# The client has to exit when the connection is lost or can't be established.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

# the client removes its fifos when it exits
has_exited() {
	[ ! -e "$XMPP_SOCKET_LOOP" ]
}

# exits_after description
exits_after() {
	wait_for has_exited
	has_exited
	assert_eq "exits after $1" 0 $?
}

new_connection() {
	unset XMPP_SOCKET_LOOP XMPP_SOCKET_CTRL XMPP_SOCKET_REPLY
	connect "$@"
}

new_connection "$default_greeting"
wait_for sent_contains '<presence/>' || fail "login did not finish"
inject '<message from="a@example.org"><body>unfini'
xmpp --next-msg > "$work/next_msg" 2>&1 &
next_msg=$!
sleep 0.5
lose_connection
wait "$next_msg"
assert_eq "waiting --next-msg fails" 4 $?
assert_contains "waiting --next-msg reports the error" "connection lost" "$(cat "$work/next_msg")"
exits_after "a lost connection"

for command in --msg-count --next-msg --disconnect
do
	output=$(xmpp "$command" 2>&1)
	assert_eq "$command fails without connection" 4 $?
	assert_contains "$command reports the error" "not connected" "$output"
done

new_connection "$default_greeting"
wait_for sent_contains '<presence/>' || fail "login did not finish"
inject '</stream:stream>'
exits_after "the server closed the stream"

# login_fails description greeting
login_fails() {
	new_connection "$2" 2> "$work/stderr"
	assert_eq "--connect fails after $1" 4 $?
	assert_eq "removes its fifos after $1" "" "$(ls "$TMPDIR")"
}

export TMPDIR="$work/tmp"
mkdir "$TMPDIR"
login_fails "a failed authentication" '<stream:stream id="1"><stream:features/><failure><not-authorized/></failure>'
assert_contains "reports the failed authentication" "authentication failed" "$(cat "$work/stderr")"
login_fails "a stream error" '<stream:stream id="1"><stream:error><host-unknown/></stream:error>'
login_fails "a failed bind" '<stream:stream id="1"><stream:features/><success/><stream:stream id="2"><stream:features/><iq type="error" id="bind1"/>'

finish
