#!/bin/sh
# Other users must not be able to access or replace the fifos.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

permissions() {
	# shellcheck disable=SC2012 # we only want the permissions
	ls -ld "$1" | cut -c1-10
}

umask 022
export TMPDIR="$work/tmp"
mkdir "$TMPDIR"
connect "$default_greeting" --debug-file "$work/debug"
wait_for sent_contains '<presence/>' || fail "login did not finish"

fifo_dir=$(dirname "$XMPP_SOCKET_LOOP")
assert_contains "creates the fifos in TMPDIR" "$TMPDIR/xmpp." "$fifo_dir"
assert_eq "directory is private" "drwx------" "$(permissions "$fifo_dir")"
assert_eq "loop fifo is private" "prw-------" "$(permissions "$XMPP_SOCKET_LOOP")"
assert_eq "control fifo is private" "prw-------" "$(permissions "$XMPP_SOCKET_CTRL")"
assert_eq "reply fifo is private" "prw-------" "$(permissions "$XMPP_SOCKET_REPLY")"
assert_eq "debug file is private" "-rw-------" "$(permissions "$work/debug")"

xmpp --disconnect
wait_for test ! -e "$fifo_dir"
[ ! -e "$fifo_dir" ]
assert_eq "removes the directory after disconnecting" 0 $?
[ -d "$TMPDIR" ]
assert_eq "keeps the parent directory" 0 $?

unset XMPP_SOCKET_LOOP XMPP_SOCKET_CTRL XMPP_SOCKET_REPLY
touch "$work/not_a_fifo"
xmpp --connect --jid bot@example.org --pass x --ncat "cat > '$work/connected'" \
	--fifo-loop "$work/not_a_fifo" > /dev/null 2>&1
assert_eq "refuses to use a file which is not a fifo" 1 $?

finish
