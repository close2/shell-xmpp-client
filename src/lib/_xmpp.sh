#!/bin/bash

# need the following variables set:
# jid: example xmpp@delta64.com
# login_pass: build it using printf '\0%s\0%s' "$username" "$password" | base64
# resource: if not provided console is used
# keep_alive: send a ping after this number of seconds, exit if there is no answer until the next one.
#   If not provided 60 is used, 0 disables it
# ncat: command which connects stdin and stdout to the server
#   use _xmpp_default_ncat to connect to the domain of the jid

# interact by providing the following functions:
#
# message_received
# xmpp_control_mode which is entered whenever the control_mode_char (\a) followed by '>' is sent
#   to the loop-fifo (with a single write)
#   in xmpp_control_mode.  Isn't called before the login has finished
# xmpp_logged_in (optional) is called once, when the login has finished
# send_msg to body
# set_status status_text
# disconnect

# _xmpp_default_ncat jid
#   Sets ncat to a command which connects to the domain of jid and verifies the certificate.
#   (Without verification anybody between us and the server could read the password.)
#   Returns 1 if jid doesn't have a valid domain.
_xmpp_default_ncat() {
	local domain="${1#*@}"
	domain=${domain%%/*}
	# ncat is executed by a shell
	case "$domain" in
		'' | -* | *[!A-Za-z0-9.-]*) return 1 ;;
	esac
	ncat="ncat --ssl-verify $domain 5223"
}

# _xmpp_run
#   Connects, runs _xmpp and returns when the connection has ended.
#   Uses the variables jid, login_pass, resource, ncat and keep_alive (seconds, 0 to disable).
#   File descriptor 3 must be the loop-fifo opened for reading and writing, 5 the loop-fifo opened
#   only for writing.  (This way SIGPIPE stops everybody who still writes after we have exited.)
_xmpp_run() {
	local ret=0
	local ticker=
	local output_dir=
	# The output is sent through a fifo, because a shell waits for all programs of a pipe.  If the
	# connection is dead, ncat doesn't exit until the kernel gives up, which might take 15 minutes.
	output_dir=$(mktemp -d "${TMPDIR:-/tmp}/xmpp.XXXXXX") || return 1
	mkfifo -m 600 "$output_dir/fifo" || return 1

	# These programs might live longer than we do: close all fifos they don't need.  (8 and 9 are
	# opened by the app version to tell waiting commands that we still exist.)
	# After ncat has exited end the stream, so that _xmpp exits as well.
	(sh -c "$ncat"; printf '</stream:stream>') < "$output_dir/fifo" >&5 3<&- 5>&- 8>&- 9>&- &
	# this waits until the fifo was opened for reading
	exec 4> "$output_dir/fifo"
	rm "$output_dir/fifo"
	rmdir "$output_dir"

	if [ "${keep_alive:=60}" -gt 0 ]
	then
		(while sleep "$keep_alive"; do printf '\005>'; done) >&5 2> /dev/null 3<&- 4>&- 5>&- 8>&- 9>&- &
		ticker=$!
	fi

	(_xmpp "$jid" "$login_pass" "$resource") <&3 >&4 4>&- 5>&-
	ret=$?
	exec 4>&-
	[ -z "$ticker" ] || kill "$ticker" 2> /dev/null
	return "$ret"
}

# _xmpp
#   processes the incoming stream.
#   If it receives an \a character followed by '>' interrupts and switches to control-mode by calling xmpp_control_mode function
#   In control mode _xmpp should never block and control!
#
#   Exits when it receives </stream:stream>, which must also be sent when the connection is lost: the
#   loop-fifo is opened for reading and writing and never has an end.
#
_xmpp() {
	local jid="$1"
	local login_pass="$2"
	local resource="${3:-console}"

	local nl=$'\n'

	IFS="$nl"

	# this is the character which must be inserted in the loop fifo in order to enter control_mode.
	# It has to be followed by '>', because we always read until the next '>'.
	local control_mode_char="$(printf '\a')"
	# the same for keep-alives, sent by _xmpp_run
	local keep_alive_char="$(printf '\005')"

	# commands we send to the xmpp server:
	local login_domain="${jid#*@}"
	login_domain=${login_domain%%/*}
	local stream_presence='<presence/>'
	local stream_ping='<iq type="get" id="ping"><ping xmlns="urn:xmpp:ping"/></iq>'
	local stream_iq_error='<iq type="error" id="%s"%s><error type="cancel"><service-unavailable xmlns="urn:ietf:params:xml:ns:xmpp-stanzas"/></error></iq>'
	local stream_status='<presence><status>%s</status></presence>'
	local stream_send_msg='<message to="%s" type="chat"><body>%s</body></message>'
	local stream_end='</stream:stream>'

	_xmpp_p() {
		debug "$1"
		printf '%s' "$1"
	}

	_xmpp_p2() {
		printf '%s' "$1"
	}

	if ! type debug > /dev/null 2>&1
	then
		debug() {
			# don't do anything
			true
		}
	fi

	local escaped=
	_xmpp_escape() {
		local input="$1"
		escaped=$(_xmpp_p2 "$input" | sed -e 's#\&#\&amp;#g' -e 's#"#\&quot;#g' -e "s#'#\\&apos;#g" -e 's#<#\&lt;#g' -e 's#>#\&gt;#g')
	}
	
	local unescaped=
	_xmpp_unescape() {
		local input="$1"
		unescaped=$(_xmpp_p2 "$input" | sed -e 's#\&quot;#"#g' -e "s#\\&apos;#'#g" -e 's#\&lt;#<#g' -e 's#\&gt;#>#g' -e 's#\&amp;#\&#g')
	}
	
	# A lost connection isn't necessarily reported by the kernel.  Therefore send a ping (XEP-0199)
	# in every interval and give up if the server hasn't sent anything until the next one.
	#
	# (A background process triggers this and not »read -t«, which in ash discards what was already
	# read.  The time is needed because intervals queue up while we are busy.)
	local logged_in=
	# how often we have to enter control mode after the login
	local control_mode_waiting=0
	local waiting_since=
	_xmpp_keep_alive() {
		local now=$(date +%s)
		if [ -n "$waiting_since" ] && [ $((now - waiting_since)) -ge "$keep_alive" ]
		then
			echo "xmpp: the server doesn't answer, giving up" >&2
			return 1
		fi
		# still waiting (but don't wait forever if the clock was changed)
		[ -n "$waiting_since" ] && [ "$now" -ge "$waiting_since" ] && return 0
		waiting_since=$now
		# requests are not allowed during login, but the server has to send something anyway
		[ -z "$logged_in" ] || _xmpp_p "$stream_ping"
	}

	# reads up to and including the next '>' into result
	#   0: data received / available
	#   100: _xmpp_control told us to disconnect
	#   101: nothing received, other side probably disconnected
	local result=""
	_xmpp_read() {
		result=
		local chunk=

		[ "$autoEnterControlMode" = "" ] || xmpp_control_mode "$autoEnterControlMode"

		# reading single characters is much slower: strings are copied for every character
		while IFS= read -r -d '>' chunk
		do
			case "$chunk" in
				*"$control_mode_char")
					# could be in the middle of a tag or text, keep what we already have
					result="$result${chunk%"$control_mode_char"}"
					# the server discards everything we send before the login has finished
					if [ -z "$logged_in" ]
					then
						control_mode_waiting=$((control_mode_waiting + 1))
					elif ! xmpp_control_mode
					then
						debug "xmpp_control_mode told us to disconnect, returning with 100"
						return 100
					fi
					;;
				*"$keep_alive_char")
					chunk=${chunk%"$keep_alive_char"}
					result="$result$chunk"
					# part of a large stanza or whitespace
					[ -z "$chunk" ] || waiting_since=
					_xmpp_keep_alive || return 101
					;;
				*)
					waiting_since=
					result="$result$chunk>"
					return 0
					;;
			esac
		done
		debug "Didn't read anything.  Loop fifo apparently 'dead'."
		return 101
	}

	# The stanza (a direct child of the stream) which is currently received.
	# We only store what we need: the first tag and the text of its <body>.
	local stanza_name=
	local stanza_tag=
	local stanza_body=
	local stanza_has_body=
	local stanza_in_body=
	# number of open xml elements
	local stanza_depth=0

	# The following functions process data of remote users.
	# * Never combine ${#x} and ${x:n}: in busybox ${#x} counts characters, but ${x:n} bytes.
	# * They must also be fast for long strings.  ${x#pattern} and ${x##pattern} try one length after
	#   the other, for 50 kB this takes up to several seconds.  They are only fast if the match is
	#   short (#) or nearly everything (##).  ${x//...} is always slow in ash.
	# * LC_ALL=C avoids slow multibyte functions in bash.  Splitting at ascii characters works
	#   without them.

	# _xmpp_split_chunk chunk: splits text<tag> into text and tag
	local text=
	local tag=
	_xmpp_split_chunk() {
		local LC_ALL=C
		text=${1%<*}
		if [ ${#text} -lt 1000 ]
		then
			tag="<${1#*<}"
		else
			tag="<${1##*<}"
		fi
	}

	# _xmpp_find_open_quote text
	#   text is (the next part of) a tag.  If it ends inside of an attribute value open_quote is set
	#   to the quote which ends this value, otherwise to an empty string.
	local open_quote=
	_xmpp_find_open_quote() {
		local LC_ALL=C
		local rest="$open_quote$1"
		local value=
		open_quote=
		if [ ${#rest} -gt 1000 ]
		then
			# remove all complete values, then everything except the first remaining quote
			# (for short tags starting sed takes longer than the loop below)
			open_quote=$(printf '%s' "$rest" | tr '\n' ' ' | \
				LC_ALL=C sed -E "s/\"[^\"]*\"|'[^']*'//g; s/[^\"']//g; s/^(.).*/\\1/")
			return 0
		fi
		while true
		do
			value=${rest%%[\"\']*}
			rest=${rest#"$value"}
			[ -n "$rest" ] || return 0
			open_quote=${rest:0:1}
			rest=${rest#?}
			case "$rest" in
				*"$open_quote"*) ;;
				*) return 0 ;;
			esac
			rest=${rest#*"$open_quote"}
			open_quote=
		done
	}

	# Text and the beginning of a tag which were received, but not yet processed, because the '>' was
	# not the end of a tag.  Appending copies the whole string, so collect short chunks first.
	local pending=
	local pending_chunks=
	_xmpp_append_pending() {
		pending_chunks="$pending_chunks$1"
		if [ ${#pending_chunks} -gt 1000 ]
		then
			pending="$pending$pending_chunks"
			pending_chunks=
		fi
	}

	# _xmpp_collect chunk
	#   Processes the output of _xmpp_read.  Such a chunk ends with '>' and contains therefore at
	#   most one tag, possibly after some text.
	#   Returns 0 if the stanza is complete.  <stream:stream> is treated as stanza, although it
	#   isn't closed until the end of the connection.
	#
	#   We must count the open elements, instead of searching for </message>:  Everybody can send us
	#   a message which contains other <message> elements with a faked sender.
	_xmpp_collect() {
		local chunk="$1"
		local tag_name=
		local is_tag=

		# is this '>' the end of a tag or part of text or of an attribute value?
		if [ -n "$open_quote" ]
		then
			_xmpp_find_open_quote "$chunk"
			[ -n "$open_quote" ] || is_tag=t
		else
			case "$chunk" in
				*'<!'*) is_tag=t ;;
				*'<'*)
					_xmpp_split_chunk "$chunk"
					_xmpp_find_open_quote "$tag"
					[ -n "$open_quote" ] || is_tag=t
					;;
			esac
		fi
		if [ -z "$is_tag" ]
		then
			_xmpp_append_pending "$chunk"
			return 1
		fi

		chunk="$pending$pending_chunks$chunk"
		pending=
		pending_chunks=
		_xmpp_split_chunk "$chunk"
		tag_name=${tag%%[[:space:]>]*}
		tag_name=${tag_name#<}

		if [ "$stanza_depth" -eq 0 ]
		then
			# ignore text between stanzas and <?xml ...?>
			case "$tag" in
				'<?'* | '<!'*) return 1 ;;
			esac
			tag_name=${tag_name%/}
			stanza_name=$tag_name
			stanza_tag=$tag
			if [ ${#tag} -gt 10000 ]
			then
				# Sender, recipient and id are much shorter, but looking for them would take long.
				debug "ignoring a stanza with too long attributes"
				stanza_name="ignored"
			fi
			stanza_body=
			stanza_has_body=
			stanza_in_body=
			case "$tag" in
				'<stream:stream'* | '</'* | *'/>') return 0 ;;
			esac
			stanza_depth=1
			return 1
		fi

		case "$tag" in
			'<!'* | '<?'*)
				[ -z "$stanza_in_body" ] || stanza_body="$stanza_body$chunk"
				;;
			'</'*)
				stanza_depth=$((stanza_depth - 1))
				if [ -n "$stanza_in_body" ] && [ "$stanza_depth" -eq 1 ]
				then
					stanza_body="$stanza_body$text"
					stanza_in_body=
				fi
				;;
			*'/>') ;;
			*)
				# only use the first body and ignore those of nested elements (XHTML, forwarded messages)
				if [ "$tag_name" = "body" ] && [ "$stanza_depth" -eq 1 ] && [ -z "$stanza_has_body" ]
				then
					stanza_has_body=t
					stanza_in_body=t
				fi
				stanza_depth=$((stanza_depth + 1))
				;;
		esac
		[ "$stanza_depth" -eq 0 ]
	}

	# _xmpp_attribute name
	#   stores the unescaped value of an attribute of the current stanza in attribute
	local attribute=
	_xmpp_attribute() {
		local LC_ALL=C
		local rest="$stanza_tag"
		local name=
		local quote=
		local value=
		attribute=
		while true
		do
			case "$rest" in
				*=*) ;;
				*) return 1 ;;
			esac
			name=${rest%%=*}
			rest=${rest#*=}
			# remove whitespace around '=' and everything before the name
			name=${name%"${name##*[![:space:]]}"}
			name=${name##*[[:space:]]}
			rest=${rest#"${rest%%[![:space:]]*}"}
			# values are enclosed in either " or '
			quote=${rest:0:1}
			rest=${rest#?}
			value=${rest%%"$quote"*}
			if [ "$name" = "$1" ]
			then
				_xmpp_unescape "$value"
				attribute=$unescaped
				return 0
			fi
			rest=${rest#*"$quote"}
		done
	}

	# _xmpp_fail message: give up (the reason sent by the server is in the debug output)
	_xmpp_fail() {
		debug "$1"
		echo "xmpp: $1" >&2
		disconnect 3
	}

	_xmpp_answer_iq() {
		# only requests are answered, never results or errors
		_xmpp_attribute type
		case "$attribute" in
			get | set) ;;
			*) return 0 ;;
		esac
		debug "answering iq request with an error"
		local id=
		local to=
		_xmpp_attribute id
		_xmpp_escape "$attribute"
		id=$escaped
		if _xmpp_attribute from
		then
			_xmpp_escape "$attribute"
			to=" to=\"$escaped\""
		fi
		_xmpp_p "$(printf "$stream_iq_error" "$id" "$to")"
	}

	_xmpp_process_message() {
		[ -n "$stanza_has_body" ] || return 0
		_xmpp_attribute type
		[ "$attribute" != "error" ] || return 0

		_xmpp_attribute from
		local message_from="$attribute"
		_xmpp_unescape "$stanza_body"
		debug "Message from $message_from: $unescaped"
		if type message_received > /dev/null 2>&1
		then
			message_received "$message_from" "$unescaped"
		fi
	}

	_xmpp_process_stanza() {
		case "$stanza_name" in
			iq) _xmpp_answer_iq ;;
			message) _xmpp_process_message ;;
			failure) _xmpp_fail "authentication failed" ;;
			stream:error) _xmpp_fail "the server reported an error and closed the stream" ;;
		esac
	}

	set_status() {
		debug "Setting status"
		local status_msg=$1
		_xmpp_escape "$status_msg"
		local status_stanza=$(printf "$stream_status" "$escaped")
		_xmpp_p "$status_stanza"
	}
	
	send_msg() {
		debug "Sending message"
		_xmpp_escape "$1"
		local to=$escaped
		_xmpp_escape "$2"
		local message=$escaped
		local msg_stanza=$(printf "$stream_send_msg" "$to" "$message")
		_xmpp_p "$msg_stanza"
	}

	disconnect() {
		_xmpp_p "$stream_end"
		exit $1
	}

	# processes input until a stanza with the name stop_on was received
	_process_input() {
		local stop_on="$1"
		local ret=0
		while true
		do
			debug "Inside process input loop (waiting for $stop_on)"
			_xmpp_read
			ret=$?; [ $ret -gt 2 ] && disconnect $ret
			debug "Received: $result"
			# Sent by the server or, if the connection was lost, by whoever started ncat.  It might
			# therefore be in the middle of a stanza.  (In text '<' is always escaped.)
			case "$result" in
				*"$stream_end") disconnect 101 ;;
			esac
			_xmpp_collect "$result" || continue
			_xmpp_process_stanza
			debug "Just processed stanza: $stanza_name"
			[ "$stop_on" != "" ] && [ "$stanza_name" = "$stop_on" ] && return 0;
		done
	}


	### MAIN ###
	_xmpp_escape "$login_domain"
	local stream_start="<stream:stream to=\"$escaped\" version=\"1.0\" xmlns=\"jabber:client\" xmlns:stream=\"http://etherx.jabber.org/streams\">"
	local stream_auth="<auth xmlns=\"urn:ietf:params:xml:ns:xmpp-sasl\" mechanism=\"PLAIN\">$login_pass</auth>"
	_xmpp_escape "$resource"
	local stream_bind="<iq id=\"bind1\" type=\"set\"><bind xmlns=\"urn:ietf:params:xml:ns:xmpp-bind\"><resource>$escaped</resource></bind></iq>"

	local ret
	# start stream
	debug "=== Sending stream_start ==="
	_xmpp_p "$stream_start"
	_process_input "stream:stream"
	_process_input "stream:features"
	
	debug "=== Sending stream_auth ==="
	# don't use _xmpp_p, the password must not be written to the debug file
	debug "(authentication data hidden)"
	_xmpp_p2 "$stream_auth"
	
	_process_input "success"

	debug "=== Sending stream_start ==="
	_xmpp_p "$stream_start"

	# and again throw away the stream:stream
	_process_input "stream:stream"
	
	debug "=== Sending stream_bind ==="
	_xmpp_p "$stream_bind"
	# we require an iq result (let's hope the iq we read is the correct one)
	_process_input "iq"
	_xmpp_attribute type
	[ "$attribute" != "error" ] || _xmpp_fail "could not bind the resource"
	
	_xmpp_p "$stream_presence"
	logged_in=t
	if type xmpp_logged_in > /dev/null 2>&1
	then
		xmpp_logged_in
	fi
	while [ "$control_mode_waiting" -gt 0 ]
	do
		control_mode_waiting=$((control_mode_waiting - 1))
		xmpp_control_mode || disconnect 100
	done

	_process_input
	disconnect 2
}

