#!/bin/sh

XMPP="$(dirname "$0")/xmpp.sh"
JID=xmpp@delta64.com
PASS_FILE="$(dirname "$0")/pass"
# only this user may stop the bot
OWNER=you@example.org

# To write debug output set XMPP_DEBUG_FILE.  It contains all messages, don't use a file in /tmp.

nl='
'

# start xmpp
unset XMPP_SOCKET_LOOP ; unset XMPP_SOCKET_CTRL ; unset XMPP_SOCKET_REPLY
connection=$("$XMPP" --connect --jid "$JID" --pass-file "$PASS_FILE") || exit 1
eval "$connection"

trap '"$XMPP" --disconnect' EXIT
trap 'exit 1' INT TERM

count=0
while true
do
	# fails if the connection is lost (use smart_restart.sh to restart the bot)
	incoming=$("$XMPP" --next-msg) || exit 1
	echo "Incoming: $incoming"

	# the first line is the sender, the rest is the message
	from=${incoming%%"$nl"*}
	message=$(printf '%s\n' "$incoming" | tail -n +2)
	echo "From: $from"
	echo "Message: $message"

	# the sender is a jid with resource: user@domain/resource
	if [ "$message" = "disconnect" ] && [ "${from%%/*}" = "$OWNER" ]
	then
		exit 0
	fi

	echo "Trying to send msg"
	"$XMPP" --msg "$from" "I can say that too!:$nl$message"

	count=$((count + 1))
	echo "Trying to set status"
	"$XMPP" --set-status "I have replied to $count messages!"
done
