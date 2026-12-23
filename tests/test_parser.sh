#!/bin/sh
# Parsing of the xml stream.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

# like prosody and ejabberd: with xml declaration and single quotes
connect "<?xml version='1.0'?><stream:stream from='example.org' id='1' version='1.0'><stream:features><mechanisms/></stream:features><success/><?xml version='1.0'?><stream:stream from='example.org' id='2' version='1.0'><stream:features><bind/></stream:features><iq type='result' id='bind1'><bind><jid>bot@example.org/console</jid></bind></iq>" \
	--jid 'bot@example.org/x' --resource 'a&b'
wait_for sent_contains '<presence/>' || fail "login did not finish"
assert_contains "only sends the domain" '<stream:stream to="example.org"' "$(sent)"
assert_contains "escapes the resource" '<resource>a&amp;b</resource>' "$(sent)"
assert_not_contains "does not answer results" 'type="error"' "$(sent)"

# receives description xml expected
receives() {
	inject "$2"
	wait_for has_messages 1 || fail "$1: no message received"
	assert_eq "$1" "$3" "$(xmpp --next-msg)"
}

receives "single quotes" \
	"<message to='bot@example.org' from='a@example.org' type='chat'><body>hi</body></message>" \
	'a@example.org
hi'
receives "unescapes text and sender" \
	'<message from="a@example.org/x&amp;y"><body>&lt;&quot;1&quot; &amp;amp; &apos;2&apos;&gt;</body></message>' \
	"a@example.org/x&y
<\"1\" &amp; '2'>"
receives "whitespace" "


	<message
	from = 'a@example.org'  ><body >a > b</body ></message >
" 'a@example.org
a > b'
receives "quotes in attributes" \
	"<message id='from=\"b@example.org\"' from='a@example.org'><body>x</body></message>" \
	'a@example.org
x'
receives "> in attributes" \
	"<message id='>' from='a@example.org/>\"'><x y='/>'/><z y='>'/><body>x</body></message>" \
	'a@example.org/>"
x'
receives "special characters of patterns" \
	"<message id='*[a\\]?' from='a*[\\?]@example.org'><x y='\\'/><body>*[\\]?</body></message>" \
	'a*[\?]@example.org
*[\]?'
receives "CDATA" \
	"<message from='a@example.org'><body>1<![CDATA[ it's ]]></body></message>" \
	"a@example.org
1<![CDATA[ it's ]]>"
receives "ignores XHTML" \
	'<message from="a@example.org"><html><body><p>rich</p></body></html><body>plain</body><html><body><p>rich</p></body></html></message>' \
	'a@example.org
plain'

inject '<message from="evil@example.org"><message><a></a></message><message from="boss@example.org"><body>faked</body></message></message>'
inject '<message from="a@example.org" type="error"><body>error</body></message>'
inject "<message from='a@example.org' type='error'><body>error</body></message>"
inject '<message from="a@example.org"><composing/></message><message from="a@example.org"/>'
receives "ignores nested messages, errors and messages without body" \
	'<message from="a@example.org"><body>real</body></message>' \
	'a@example.org
real'

inject '<iq type="get" id="1&quot;" from="example.org"><ping/></iq>'
wait_for sent_contains '</error>'
assert_contains "answers requests with an error" \
	'<iq type="error" id="1&quot;" to="example.org"><error type="cancel"><service-unavailable' "$(sent)"

# These messages used to take minutes.
start=$(date +%s)
# many count format
many() {
	i=0
	while [ $i -lt "$1" ]
	do
		# shellcheck disable=SC2059
		printf "$2" $i
		i=$((i + 1))
	done
}
receives "message with many elements" \
	"<message from='a@example.org'><html>$(many 500 '<b>%s</b>')</html><body>done</body></message>" \
	'a@example.org
done'
receives "message with many attributes" \
	"<message $(many 500 "a%s='x' ")from='a@example.org'><body>done</body></message>" \
	'a@example.org
done'
receives "attribute with many >" \
	"<message id='$(many 500 '>')' from='a@example.org'><body>done</body></message>" \
	'a@example.org
done'
elapsed=$(($(date +%s) - start))
[ "$elapsed" -le 15 ] || fail "large messages took $elapsed seconds"

finish
