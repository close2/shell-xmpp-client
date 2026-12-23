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

finish
