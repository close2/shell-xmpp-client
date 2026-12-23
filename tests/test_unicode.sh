#!/bin/sh
# Text and addresses which are not ascii.  (In busybox ${#x} counts characters, but ${x:n} bytes.)
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

connect "$default_greeting"
wait_for sent_contains '<presence/>' || fail "login did not finish"

inject '<message id="ä€ä€" from="jürgen@example.org/€"><body>grüße &amp; €</body></message><message type="chat" from="b@example.org"><body>zwei ä</body></message>'
inject '<message from="c@example.org"><body>ä > ö</body></message>'
wait_for has_messages 3
assert_eq "counts messages" 3 "$(xmpp --msg-count)"
assert_eq "first message" 'jürgen@example.org/€
grüße & €' "$(xmpp --next-msg)"
assert_eq "second message" 'b@example.org
zwei ä' "$(xmpp --next-msg)"
assert_eq "third message" 'c@example.org
ä > ö' "$(xmpp --next-msg)"

xmpp --msg "jürgen@example.org" ".ä€"
wait_for sent_contains '</message>'
assert_contains "sends text" '<message to="jürgen@example.org" type="chat"><body>.ä€</body>' "$(sent)"

finish
