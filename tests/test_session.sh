#!/bin/sh
# Login, sending, receiving and setting the status.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

connect "$default_greeting"
wait_for sent_contains '<presence/>' || fail "login did not finish"
assert_contains "authenticates" 'mechanism="PLAIN">c2VjcmV0</auth>' "$(sent)"
assert_contains "binds the resource" '<resource>console</resource>' "$(sent)"

assert_eq "no messages at first" 0 "$(xmpp --msg-count)"

inject '<message from="a@example.org/x" type="chat"><body>1 &lt; 2</body></message>'
wait_for has_messages 1
assert_eq "counts messages" 1 "$(xmpp --msg-count)"
assert_eq "returns sender and unescaped text" 'a@example.org/x
1 < 2' "$(xmpp --next-msg)"
assert_eq "removes returned messages" 0 "$(xmpp --msg-count)"

xmpp --msg "a@example.org" "<\"it's\" & more>"
wait_for sent_contains '</message>'
assert_contains "escapes sent text" '&lt;&quot;it&apos;s&quot; &amp; more&gt;' "$(sent)"

xmpp --set-status "busy"
wait_for sent_contains '</status>'
assert_contains "sets the status" 'busy' "$(sent)"

finish
