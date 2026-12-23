#!/bin/sh
# Large messages, and commands which arrive in the middle of a message.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

connect "$default_greeting"
wait_for sent_contains '<presence/>' || fail "login did not finish"

text=$(head -c 50000 /dev/zero | tr '\0' 'x')
start=$(date +%s)
inject "<message from='a@example.org'><body>$text</body></message>"
wait_for has_messages 1
assert_eq "receives large messages" "a@example.org
$text" "$(xmpp --next-msg)"
elapsed=$(($(date +%s) - start))
[ "$elapsed" -le 5 ] || fail "reading took $elapsed seconds"

inject "<message from='a@exam"
assert_eq "accepts commands inside of a tag" 0 "$(xmpp --msg-count)"
inject "ple.org'><body>one
 t"
assert_eq "accepts commands inside of text" 0 "$(xmpp --msg-count)"
inject "wo</body></message>"
wait_for has_messages 1
assert_eq "message is not changed by commands" "a@example.org
one
 two" "$(xmpp --next-msg)"

# worst cases for the parser, all about 50 kB
repeat() {
	head -c "$2" /dev/zero | tr '\0' 'x' | sed "s/x/$1/g"
}
receives_fast() {
	start=$(date +%s)
	inject "$2"
	wait_for has_messages 1 || fail "$1: no message received"
	assert_eq "$1" "a@example.org
done" "$(xmpp --next-msg)"
	elapsed=$(($(date +%s) - start))
	[ "$elapsed" -le 6 ] || fail "$1: took $elapsed seconds"
}
end="<body>done</body></message>"
receives_fast "many elements" "<message from='a@example.org'><x>$(repeat '<a\/>' 12000)</x>$end"
receives_fast "a long attribute" "<message from='a@example.org'><x a='$(repeat 'x' 50000)'/>$end"
receives_fast "many attributes" "<message from='a@example.org'><x $(repeat "a='>' " 8000)/>$end"
receives_fast "many attributes of the message" "<message $(repeat "a='1' " 1600) from='a@example.org'>$end"
receives_fast "> in an attribute" "<message from='a@example.org'><x a='$(repeat '>' 20000)'/>$end"
receives_fast "a stanza with too many attributes is ignored" \
	"<message $(repeat "a='1' " 8000) from='b@example.org'>$end<message from='a@example.org'>$end"

finish
