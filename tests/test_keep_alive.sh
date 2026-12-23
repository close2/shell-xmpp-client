#!/bin/sh
# The client has to notice that the connection is dead, although nobody closes it.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

has_exited() {
	[ ! -e "$XMPP_SOCKET_LOOP" ]
}

connect "$default_greeting" --keep-alive 1
wait_for sent_contains '<ping xmlns="urn:xmpp:ping"/>'
assert_contains "sends pings" '<iq type="get" id="ping"><ping xmlns="urn:xmpp:ping"/></iq>' "$(sent)"
# this is not an answer to a ping, but shows that the connection still works
inject '<message from="a@example.org"><body>one'
for _ in 1 2 3 4 5 6 7 8
do
	inject ' .'
	sleep 0.5
done
inject '</body></message>'
wait_for has_messages 1
assert_eq "stays connected, pings don't change messages" 'a@example.org
one . . . . . . . .' "$(xmpp --next-msg)"
xmpp --disconnect
wait_for has_exited

# A dead connection: the server is silent and ncat keeps running.
unset XMPP_SOCKET_LOOP XMPP_SOCKET_CTRL XMPP_SOCKET_REPLY
connect "$default_greeting" --keep-alive 1 \
	--ncat "sh '$tests_dir/fake_server.sh' '$work'; sleep 30" 2> "$work/stderr"
xmpp --next-msg > /dev/null 2>&1
assert_eq "waiting --next-msg fails if the server is silent" 4 $?
wait_for has_exited
has_exited
assert_eq "exits if the server is silent" 0 $?
assert_contains "reports it" "doesn't answer" "$(cat "$work/stderr")"

unset XMPP_SOCKET_LOOP XMPP_SOCKET_CTRL XMPP_SOCKET_REPLY
connect "" --keep-alive 1 2> "$work/stderr"
wait_for has_exited
has_exited
assert_eq "exits if the server is silent during login" 0 $?
assert_not_contains "sends no pings during login" "ping" "$(sent)"

unset XMPP_SOCKET_LOOP XMPP_SOCKET_CTRL XMPP_SOCKET_REPLY
connect "$default_greeting" --keep-alive 0
sleep 2.5
assert_not_contains "can be disabled" "ping" "$(sent)"
assert_eq "stays connected without pings" 0 "$(xmpp --msg-count)"

finish
