#!/bin/sh

# We need some extensions which bash and busybox ash support, but for instance dash (/bin/sh of
# debian and ubuntu) doesn't.
if ! ( x=ab; [ "${x:1}" = b ] && [ $'a' = a ] && printf 'a>' | read -r -d '>' x ) 2> /dev/null
then
	# $0 is the script which includes this file
	command -v bash > /dev/null 2>&1 && exec bash "$0" "$@"
	echo "$0: please use bash or ash of busybox 1.28 or later" >&2
	exit 1
fi

_XMPP="$(dirname "$0")/_xmpp.sh"

# need the following variables set:
# jid: example xmpp@delta64.com
# login_pass: build it using printf '\0%s\0%s' "$username" "$password" | base64
# resource: if not provided console is used
# keep_alive: send a ping after this number of seconds and exit if the server hasn't answered until
#   the next one.  If not provided 60 is used, 0 disables it
# ncat: if not provided "ncat --ssl-verify <domain of jid> 5223" is used

### INSERT _XMPP LIB HERE ###
. "$_XMPP"

(
	if [ -z "$ncat" ] && ! _xmpp_default_ncat "$jid"
	then
		echo "no valid domain in jid, please set ncat" >&2
		exit 1
	fi

	# mktemp creates a directory which only we can access
	tmpDir=$(mktemp -d "${TMPDIR:-/tmp}/xmpp.XXXXXX") || exit 1
	tmpFifo="$tmpDir/fifo"

	controlModeEvery=${control_mode_every:-10}

	mkfifo -m 600 "$tmpFifo" || exit 1
	exec 3<>"$tmpFifo"
	exec 5>"$tmpFifo"
	rm "$tmpFifo"
	rmdir "$tmpDir"

	if [ "$controlModeEvery" -gt 0 ]
	then
		# enter control mode every 10 seconds by sending the control_mode_char (\a) and '>'
	        (while sleep "$controlModeEvery"; do printf '\a>'; done) >&5 3<&- 5>&- &
	        trap "kill $!" EXIT
	fi

	_xmpp_run
)

