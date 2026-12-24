#!/bin/sh
# The password must not show up in any output.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

umask 022
connect "$default_greeting" --resource "it's me" --debug-file "$work/debug"
wait_for sent_contains '<presence/>' || fail "login did not finish"

assert_contains "sends the password to the server" 'c2VjcmV0' "$(sent)"
assert_not_contains "connect output does not contain the password" 'c2VjcmV0' "$connect_output"
assert_contains "connect output shows how to call it with eval" \
	"xmpp.sh --connect --jid bot@example.org --pass *** --ncat" "$connect_output"
assert_contains "quotes arguments" "--resource 'it'\\''s me'" "$connect_output"
assert_not_contains "debug file does not contain the password" 'c2VjcmV0' "$(cat "$work/debug")"
# shellcheck disable=SC2012 # we only want the permissions
assert_eq "debug file is private" "-rw-------" "$(ls -l "$work/debug" | cut -c1-10)"

# multi-line arguments must not break out of the comments: the output is passed to eval
xmpp --disconnect
wait_for test ! -e "$XMPP_SOCKET_LOOP"
unset XMPP_SOCKET_LOOP XMPP_SOCKET_CTRL XMPP_SOCKET_REPLY
output=$(xmpp --connect --jid 'x
echo injected' --pass x --ncat "sh '$tests_dir/fake_server.sh' '$work'")
assert_contains "accepts arguments with several lines" "echo injected" "$output"
assert_eq "output consists of variables and comments" "" \
	"$(printf '%s\n' "$output" | grep -v -e '^#' -e '^XMPP_SOCKET_CTRL=')"

long=0123456789012345678901234567890123456789
password="$long\\"
output=$(printf '%s\n' "$long" "$password" | xmpp --generate-password 2> /dev/null)
assert_eq "generates the password in one line, without prompts" \
	"$(printf '\0%s\0%s' "$long" "$password" | base64 | tr -d '\n')" "$output"

finish
