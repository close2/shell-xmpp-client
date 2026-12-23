#!/bin/sh
# Message text has to survive unchanged in both directions.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

connect "$default_greeting"
wait_for sent_contains '<presence/>' || fail "login did not finish"

inject '<message from="a@example.org"><body>/*</body></message>'
wait_for has_messages 1
assert_eq "wildcards in received messages are not expanded" 'a@example.org
/*' "$(xmpp --next-msg)"

inject '<message from="a@example.org"><body>one

.two
  three</body></message>'
wait_for has_messages 1
assert_eq "keeps empty lines, leading dots and indentation" 'a@example.org
one

.two
  three' "$(xmpp --next-msg)"

inject '<message from="a@example.org"><body>m1</body></message><message from="b@example.org"><body>m2</body></message>'
wait_for has_messages 2
assert_eq "returns the first of two messages" 'a@example.org
m1' "$(xmpp --next-msg)"
inject '<message from="c@example.org"><body>m3</body></message>'
wait_for has_messages 2
assert_eq "returns only the second message" 'b@example.org
m2' "$(xmpp --next-msg)"
assert_eq "returns the third message" 'c@example.org
m3' "$(xmpp --next-msg)"

inject '<message from="a@example.org"><body>.

..</body></message>'
wait_for has_messages 1
assert_eq "keeps lines which look like the end marker" 'a@example.org
.

..' "$(xmpp --next-msg)"

xmpp --msg a@example.org 'one

.two /*'
wait_for sent_contains '</message>'
assert_contains "sends text unchanged" '<body>one

.two /*</body>' "$(sent)"

xmpp --set-status '.away /*'
wait_for sent_contains '</status>'
assert_contains "sends the status unchanged" '<status>.away /*</status>' "$(sent)"

finish
