#!/bin/sh

# We need some extensions which bash and busybox ash support, but for instance dash (/bin/sh of
# debian and ubuntu) doesn't.
if ! ( x=ab; [ "${x:1}" = b ] && [ $'a' = a ] && printf 'a>' | read -r -d '>' x ) 2> /dev/null
then
	command -v bash > /dev/null 2>&1 && exec bash "$0" "$@"
	echo "$0: please use bash or ash of busybox 1.28 or later" >&2
	exit 1
fi

_XMPP="$(dirname "$0")/_xmpp.sh"
control_mode_char="$(printf '\a')"

# the fifos and the debug file contain private messages, nobody else may access them
umask 077

# get debug_file from arguments _or_ ENV
# loop_fifo

debug() {
	[ -z "$debug_file" ] || printf '%s\n' "$1" >> "$debug_file"
}

# quote text: quote text if necessary, so that it can be pasted into a shell
quoted=
quote() {
	quoted="$1"
	case "$1" in
		'' | *[!A-Za-z0-9_./@:=-]*) ;;
		*) return ;;
	esac
	quoted="'$(printf '%s' "$1" | sed "s/'/'\\\\''/g")'"
}

# The command line without the password.  It is written to stdout and to the debug file.
quote "$0"
calledWith="$quoted"
hide_next=
for arg in "$@"
do
	if [ -n "$hide_next" ]
	then
		calledWith="$calledWith ***"
	else
		quote "$arg"
		calledWith="$calledWith $quoted"
	fi
	hide_next=
	[ "$arg" = "--pass" ] && hide_next=t
done

# first parse env-variables
debug_file="$XMPP_DEBUG_FILE"
# (--connect creates a private directory for fifos without a name)
fifo_control=$XMPP_SOCKET_CTRL
fifo_reply=$XMPP_SOCKET_REPLY
fifo_loop=$XMPP_SOCKET_LOOP

# then set some variables we probably never change
nl=$'\n'

IFS="$nl"

jid=
login_pass=
resource="console"
keep_alive=60
# if not provided: connect to the domain of the jid
ncat=

# Commands
cmd_connect="connect"
cmd_message="msg"
cmd_status="set-status"
cmd_msg_count="msg-count"
cmd_next_msg="next-msg"
cmd_cancel_next_msg="cancel-next-msg"
cmd_help="help"
cmd_gen_pass="generate-password"
cmd_disconnect="disconnect"
arg_jid="jid"
arg_pass="pass"
arg_pass_file="pass-file"
arg_resource="resource"
arg_ncat="ncat"
arg_fifo_loop="fifo-loop"
arg_fifo_reply="fifo-reply"
arg_fifo_control="fifo-control"
arg_no_eval_output="no-eval-output"
arg_debug_file="debug-file"
arg_keep_fifos="keep-fifos"
arg_keep_alive="keep-alive"

# printUsage
printUsage() {
	echo "USAGE:"
	echo "* Start connection:"
	echo "	$0 --$cmd_connect --$arg_jid jid [--$arg_resource console] {--$arg_pass password | --$arg_pass_file file} [--$arg_ncat \"ncat --ssl-verify example.org 5223\"]"
	echo "	Example: $0 --$cmd_connect --$arg_jid bot@gmail.com --$arg_pass_file ~/.gmail_password"
	echo "	  Waits until the login has finished.  The exit code is 4 if it failed"
	echo "	  Other local users can see --$arg_pass in the process list, prefer --$arg_pass_file"
	echo "	  Possible optional arguments:"
	echo "	    --$arg_ncat: command which connects to the server.  Default is port 5223 of the jid's domain."
	echo "	      Use --ssl-verify, otherwise the password might be sent to somebody else.  Add"
	echo "	      --ssl-trustfile file.pem if the certificate is not signed by a well-known authority"
	echo "	    --$arg_no_eval_output: don't output eval commands"
	echo "	    --$arg_fifo_loop, --$arg_fifo_reply, --$arg_fifo_control: specify names for fifos"
	echo "	    --$arg_debug_file: debug output will be appended to this file (stderr would be /dev/fd/2)"
	echo "	    --$arg_keep_alive: send a ping after this number of seconds and exit if the server hasn't"
	echo "	      answered until the next one.  Default is 60, 0 disables it"
	echo "	    --$arg_keep_fifos: don't delete fifos after disconnection"
	echo "* Get number of messages waiting for retrieval:"
	echo "	$0 --$cmd_msg_count"
	echo "	Example: $0 --$cmd_msg_count"
	echo "    Example Output:"
	echo "      2"
	echo "* Retrieve (and remove) next message:"
	echo "	$0 --$cmd_next_msg"
	echo "	Example: $0 --$cmd_next_msg"
	echo "    Example Output:"
	echo "      somebody@gmail.com/resource1"
	echo "      actual message"
	echo "      possibly over multiple lines"
	echo "* Send message:"
	echo "	$0 --$cmd_message to_jid txt"
	echo "	Example: $0 --$cmd_message somebody@gmail.com \"\$(printf 'Hello\nnice to see you')\""
	echo "* Set status:"
	echo "	$0 --$cmd_status txt"
	echo "	Example: $0 --$cmd_status \"bot is waiting\""
	echo "* Disconnect:"
	echo "  $0 --$cmd_disconnect"
	echo "* Generate password for either --$arg_pass or for --$arg_pass_file"
	echo "	$0 --$cmd_gen_pass"
	echo "	Example: (umask 077; $0 --$cmd_gen_pass > ~/.gmail_password)"
	echo "* Print this help:"
	echo "	$0 --help"
	echo
	echo
}

# throwError exit_code message
throwError() {
	# stdout is meant to be passed to eval
	{
		printf '%b\n' "$2"
		echo
		echo
		printUsage
	} >&2
	exit "$1"
}

# then parse options and overwrite default values
cmd=
argument1=
argument2=
output_eval="t"
keep_fifos="f"
while [ $# -gt 0 ]
do
	required=1
	case "$1" in
		"--$arg_pass_file" | "--$arg_pass" | "--$arg_jid" | "--$arg_resource" | "--$arg_ncat" | \
		"--$arg_fifo_loop" | "--$arg_fifo_reply" | "--$arg_fifo_control" | "--$arg_debug_file" | \
		"--$arg_keep_alive" | \
		"--$cmd_status")
			required=2
			;;
		"--$cmd_message")
			required=3
			;;
	esac
	[ $# -ge "$required" ] || throwError 1 "$1: missing argument"

	case "$1" in
		"--$arg_pass_file")
			login_pass="$(cat "$2")" || exit 1
			shift 2
			;;
		"--$arg_pass")
			login_pass="$2"
			shift 2
			;;
		"--$arg_jid")
			jid="$2"
			shift 2
			;;
		"--$arg_resource")
			resource="$2"
			shift 2
			;;
		"--$arg_ncat")
			ncat="$2"
			shift 2
			;;
		"--$arg_fifo_loop")
			fifo_loop="$2"
			shift 2
			;;
		"--$arg_fifo_reply")
			fifo_reply="$2"
			shift 2
			;;
		"--$arg_fifo_control")
			fifo_control="$2"
			shift 2
			;;
		"--$arg_keep_alive")
			keep_alive="$2"
			case "$keep_alive" in
				'' | *[!0-9]*) throwError 1 "--$arg_keep_alive: not a number of seconds" ;;
			esac
			shift 2
			;;
		"--$arg_no_eval_output")
			output_eval="f"
			shift 1
			;;
		"--$arg_debug_file")
			debug_file="$2"
			shift 2
			;;
		"--$arg_keep_fifos")
			keep_fifos="t"
			shift 1
			;;
		"--$cmd_connect")
			cmd="$cmd_connect"
			shift 1
			;;
		"--$cmd_message")
			cmd="$cmd_message"
			argument1="$2"
			argument2="$3"
			shift 3
			;;
		"--$cmd_status")
			cmd="$cmd_status"
			argument1="$2"
			shift 2
			;;
		"--$cmd_msg_count")
			cmd="$cmd_msg_count"
			shift 1
			;;
		"--$cmd_next_msg")
			cmd="$cmd_next_msg"
			shift 1
			;;
		# no cmd_cancel_next_msg !
		"--$cmd_gen_pass")
			cmd="$cmd_gen_pass"
			shift 1
			;;
		"--$cmd_disconnect")
			cmd="$cmd_disconnect"
			shift 1
			;;
		"--$cmd_help")
			if [ "$cmd" = "" ]
			then
				cmd="$cmd_help"
			fi
			printUsage
			shift 1
			;;
		*)
			throwError 1 "$0: unparseable option $1"
			;;
	esac
done

if [ -n "$debug_file" ]
then
	export XMPP_DEBUG_FILE="$debug_file"
	# the debug file contains private messages, don't let other users read it
	# (it might also be a device like /dev/fd/2)
	[ -e "$debug_file" ] || ( umask 077; : >> "$debug_file" )
fi
debug "Called with: $calledWith"


# _xmpp
#   processes the incoming stream.
#   If it receives an \a character followed by '>' interrupts and switches to control-mode
#   i.e. reads from control fifo, acts on command and then continues to process
#   normal xmpp stream.
#   In control mode _xmpp should never block and control
#   commands are therefore designed that _xmpp always knows if there is a next line for the command.
#
# The fifos:
#   fifo_loop:
#     connects the output of ncat to the input of _xmpp (via _prepare_input).  It is also
#     used to inform _xmpp that a new command is waiting on the control_fifo.
#   fifo_control:
#     by writing 'message\nto\nthis\nis a multi-line message\n.\n' into this pipe and
#     then sending a \a> into the loop fifo _xmpp switches from message processing
#     to control mode where it processes the command.
#     Every entity which might be longer than one line has to end with '.\n' (which will
#     be discarded.  '..' on the beginning of a line will be replaced with '.'.
#   fifo_reply:
#     if the control mode of _xmpp wants to send anything back to the caller it writes to this
#     fifo.  As _xmpp should never block in control mode the caller _must_ read the answer
#     immediately.  The replies are designed in a way to prevent blockage for the caller as well.
#   fifo_messages:
#     received messages for --next-msg.  This command might wait for a long time, during which other
#     commands must be possible.  It has therefore its own fifo.
#
# Only one command at a time may use the fifos, and only one --next-msg can wait for a message.  They
# use flock (on the fifos itself), as such a lock disappears when a command is killed.
#

_xmpp_reply_p() {
	debug "To reply fifo: $1"
	if [ -z "$2" ]
	then
		printf '%s' "$1"
	else
		printf '%s\n' "$1"
	fi
}

# _escape_lines text
#   Prepares text for the fifos: lines starting with '.' get an additional '.' and every line,
#   including the last one, ends with a newline.  The result is stored in escaped_lines.
#   (Don't use an unquoted »for line in $text«: it drops empty lines and expands wildcards in
#   text, which might come from a remote user, to file names.)
escaped_lines=
_escape_lines() {
	# command substitution removes trailing newlines, the additional '.' protects them
	escaped_lines=$(printf '%s\n' "$1" | sed 's/^\./../'; printf '.')
	escaped_lines=${escaped_lines%.}
}

received_messages=""
received_messages_count=0
message_received() {
	local from="$1"
	local message="$2"

	_escape_lines "$message"
	received_messages="$received_messages$from$nl$escaped_lines.$nl"
	debug "new received messages: »$received_messages«"
	received_messages_count=$(( $received_messages_count + 1 ))
}

# set to $cmd_next_msg while a --next-msg is waiting: _xmpp calls xmpp_control_mode with this command
# after everything it receives
autoEnterControlMode=
# return values: 0 means continue; 1 means disconnect
xmpp_control_mode() {
	debug "Entering control mode (fifo: $fifo_control)"
	# read one command from fifo_control and send reply to fifo_reply
	local in_line=$1
	local from=""
	local to=""
	local txt=""
	local line=""

        # only not empty if autoEnter?
        if [ "$in_line" = "" ]
	then
		debug "Opening fifo_control read/write"
		# we have to close fifo_control before sending our reply
		# otherwise we have a race condition, where the command receives
		# for instance the message count, sends another command, even though
		# we haven't closed fifo_control yet.  The $control_mode_char will
		# not block (fifo_loop is also opened with <>).
		# We possibly close fifo_control right after the new command,
		# effectively discarding it.  We will however read the $control_mode_char
		# and reenter control_mode waiting for a command we discarded by
		# closing fifo_control too late.
		exec 20<>$fifo_control
		# there must be a command in fifo control (we have received a single \a)
		debug "control mode, read from fifo ($$)"
		read -r in_line < $fifo_control
		debug "Read from control »$in_line«"
        else
		debug "was called because of autoEnter with Command: »$in_line«"
        fi
	if [ "$in_line" = "$cmd_msg_count" ]
	then
		exec 20<&-
		debug "Sending message count: $received_messages_count"
		_xmpp_reply_p "$received_messages_count" "nl" > $fifo_reply
	fi
	if [ "$in_line" = "$cmd_disconnect" ]
	then
		debug "Disconnect! Returning from _xmpp_control_mode with 1"
		# just to be sure close fifo_control
		exec 20<&-
		return 1;
	fi
	if [ "$in_line" = "$cmd_cancel_next_msg" ]
	then
		debug "Canceling --$cmd_next_msg"
		autoEnterControlMode=
		exec 20<&-
		_xmpp_reply_p "OK" "nl" > $fifo_reply
	fi
	if [ "$in_line" = "$cmd_next_msg" ]
	then
		exec 20<&-
		if [ "$1" = "" ]
		then
			# the command is accepted, the message will be sent to fifo_messages
			_xmpp_reply_p "OK" "nl" > "$fifo_reply"
		fi
		if [ "$received_messages_count" -gt "0" ]
		then
			received_messages_count=$(( $received_messages_count - 1 ))
			# Escaped lines never consist of a single '.', the first one is the end marker.
			# (sed, because ${received_messages#...} is very slow for long texts.  The additional
			# '.' protects trailing newlines from command substitution.)
			local next_message="${received_messages%%"$nl.$nl"*}$nl.$nl"
			received_messages=$(printf '%s' "$received_messages" | sed '1,/^\.$/d'; printf '.')
			received_messages=${received_messages%.}
			_xmpp_reply_p "$next_message" > "$fifo_messages"
			autoEnterControlMode=
			debug "done sending to fifo reply"
                else
                        autoEnterControlMode="$cmd_next_msg"
		fi
	fi

	_read_txt_block() {
		local line=""
		local separator=""
		while true
		do
			debug "_read_txt_block, read from fifo ($$)"
			read -r line < "$fifo_control"
			debug "read: $line"
			if [ "$line" = "." ]
			then
				break
			fi
			# the newline separates lines, the first line must not start with one
			txt="$txt$separator${line#.}"
			separator="$nl"
		done
		debug "_read_txt_block done: $txt"
	}
	if [ "$in_line" = "$cmd_message" ]
	then
		debug "read to (message), read from fifo ($$)"
		read -r to < "$fifo_control"
		debug "  to $to"
		_read_txt_block
		send_msg "$to" "$txt"
		exec 20<&-
		_xmpp_reply_p "OK" "nl" > $fifo_reply
	fi
	if [ "$in_line" = "$cmd_status" ]
	then
		debug "read txt (status), read from fifo ($$)"
		_read_txt_block
		set_status "$txt"
		exec 20<&-
		_xmpp_reply_p "OK" "nl" > $fifo_reply
	fi
	debug "Returning from _xmpp_control_mode with 0"
	# close file-descriptor again (should already be closed!)
	exec 20<&-
	return 0;
}

# tell --connect that commands are possible now
xmpp_logged_in() {
	_xmpp_reply_p "OK" "nl" > "$fifo_reply"
}

### INSERT _XMPP LIB HERE ###
. "$_XMPP"

# without flock commands must not be used at the same time
command -v flock > /dev/null 2>&1 || flock() { return 0; }

end_command() {
	exec 7<&-
}

_start() {
	local jid="$1"
	local resource="$2"
	local login_pass="$3"
	local ncat="$4"
	local fifo_loop="$5"
	local fifo_control="$6"
	local fifo_reply="$7"
	local output_eval="$8"
	local keep_fifos="$9"

	debug "Starting xmpp-client with jid: $jid/$resource.  ncat is $ncat.  Fifos: loop: $fifo_loop, command: $fifo_control, reply: $fifo_reply"

	# make the fifos
	for fifo in "$fifo_loop" "$fifo_control" "$fifo_reply" "$fifo_messages"
	do
		local fifo_dir=$(dirname "$fifo")
		mkdir -p "$fifo_dir" 2> /dev/null > /dev/null
		# (busybox mkfifo ignores umask, therefore -m)
		# reuse fifos from a previous connection (--keep-fifos), but only our own
		if ! { [ -p "$fifo" ] && [ -O "$fifo" ]; } && ! mkfifo -m 600 "$fifo"
		then
			echo "$0: could not create fifo $fifo" >&2
			exit 1
		fi
	done
	
	on_exit() {
		debug "on_exit (keep_fifos: $keep_fifos)"
		if [ "$keep_fifos" = "f" ]
		then
			for fifo in "$fifo_loop" "$fifo_control" "$fifo_reply" "$fifo_messages"
			do
				debug "Deleting $fifo"
				local fifo_dir=$(dirname "$fifo")
				rm "$fifo"
				rmdir "$fifo_dir" 2> /dev/null > /dev/null
			done
		fi
	}

	# Nobody may send a command before the login has finished: hold the lock of begin_command.
	exec 7<>"$fifo_loop"
	flock 7
	# If the client exits it closes the last descriptor for writing and we get an end of file.
	# (Open for reading and writing first, because this doesn't wait for anybody.)
	exec 9<>"$fifo_reply"
	exec 6<"$fifo_reply"

	# this goes into background and will stay alive
	(
		exec 3<>"$fifo_loop"
		exec 5>"$fifo_loop"
		exec 8<>"$fifo_messages"

		trap on_exit EXIT
		_xmpp_run
	) >/dev/null 6<&- 7>&- &
	# disconnect stdout so that command substitution does not block
	local client=$!
	exec 9>&-

	# don't leave a client behind which nobody knows
	trap 'printf "</stream:stream>" >&7; exit 1' INT TERM
	local answer=
	if ! read -r answer <&6
	then
		# it still has to remove the fifos
		wait "$client"
		echo "$0: login failed" >&2
		exit 4
	fi
	trap - INT TERM
	exec 6<&-
	end_command

	if [ "$output_eval" = "t" ]
	then
		echo -n "XMPP_SOCKET_CTRL=\"$fifo_control\";"
		echo -n "export XMPP_SOCKET_CTRL;"
		echo -n "XMPP_SOCKET_REPLY=\"$fifo_reply\";"
		echo -n "export XMPP_SOCKET_REPLY;"
		echo -n "XMPP_SOCKET_LOOP=\"$fifo_loop\";"
		echo "export XMPP_SOCKET_LOOP;"
		echo "# Whenever you want to communicate with this xmpp instance you have to provide"
		echo "# the following sockets, either by passing the arguments --$arg_fifo_loop, --$arg_fifo_reply and --$arg_fifo_control"
		echo "# or by setting the ENV variables XMPP_SOCKET_LOOP, XMPP_SOCKET_CTRL and XMPP_SOCKET_REPLY"
		echo "# Easiest way is to just copy paste and execute the next lines."
		echo "# (You can automate this the next time using eval: "
		# every line has to be a comment, otherwise eval would execute it
		printf 'eval "$(%s)"\n' "$calledWith" | sed 's/^/# /'
		echo "# )"
	fi
}

switchToControlMode() {
	debug "Sending control_mode_char to fifo_loop"
	# _xmpp always reads until the next '>'
	printf '%s>' "$control_mode_char" > "$fifo_loop"
}


if [ "$cmd" = "$cmd_connect" ]
then
	# assume we should connect
	# verify all necessary information is provided
	errorMessage=""
	if [ "$jid" = "" ]
	then
		errorMessage="$errorMessage\njid not provided"
	fi
	if [ "$login_pass" = "" ]
	then
		errorMessage="$errorMessage\npassword not provided"
	fi
	if [ "$jid" != "" ] && [ "$ncat" = "" ] && ! _xmpp_default_ncat "$jid"
	then
		errorMessage="$errorMessage\nno valid domain in jid, please provide --$arg_ncat"
	fi
	if [ "$errorMessage" != "" ]
	then
		throwError 1 "$errorMessage"
	fi

	if [ -z "$fifo_loop" ] || [ -z "$fifo_control" ] || [ -z "$fifo_reply" ]
	then
		# don't use a predictable name: another user could have created it already
		private_dir=$(mktemp -d "${TMPDIR:-/tmp}/xmpp.XXXXXX") || exit 1
		fifo_loop=${fifo_loop:-"$private_dir/fifo.loop"}
		fifo_control=${fifo_control:-"$private_dir/fifo.control"}
		fifo_reply=${fifo_reply:-"$private_dir/fifo.reply"}
	fi

	fifo_messages="$fifo_reply.messages"
	debug "Calling _start from $$"
	_start "$jid" "$resource" "$login_pass" "$ncat" "$fifo_loop" "$fifo_control" "$fifo_reply" "$output_eval" "$keep_fifos"
fi


check_connection() {
	if ! [ -p "$fifo_loop" ] || ! [ -p "$fifo_control" ] || ! [ -p "$fifo_reply" ] || ! [ -p "$fifo_messages" ]
	then
		echo "$0: not connected" >&2
		exit 4
	fi
}

# wait until no other command uses the fifos
begin_command() {
	exec 7<>"$fifo_loop"
	flock 7
	# the connection might have been closed while we were waiting
	check_connection
}

case "$cmd" in
	"$cmd_message" | "$cmd_status" | "$cmd_msg_count" | "$cmd_next_msg" | "$cmd_disconnect")
		fifo_messages="$fifo_reply.messages"
		check_connection
		;;
esac

if [ "$cmd" = "$cmd_message" ]
then
	_msg=
	debug "Message called with $argument1 and $argument2"
	# send a message
	# verify all necessary information is provided
	if [ "$argument2" = "" ]
	then
		throwError 2 "Destination or message not given"
	fi
	# send control_mode_char to loop fifo and message to control fifo
	begin_command
	switchToControlMode
	printf '%s\n' "$cmd" > "$fifo_control"
	# send destination to control pipe
	printf '%s\n' "$argument1" > "$fifo_control"
	_escape_lines "$argument2"
	# end message with .
	_msg="$escaped_lines.$nl"
	debug "Sending to fifo_control: ***$_msg***"
	printf '%s' "$_msg" > "$fifo_control"
	head -n 1 < "$fifo_reply" > /dev/null
	end_command
fi

if [ "$cmd" = "$cmd_status" ]
then
	_status=
	debug "Status called with $argument1"
	# set status
	# verify all necessary information is provided
	if [ "$argument1" = "" ]
	then
		throwError 3 "Status not given!"
	fi
	# send control_mode_char to loop fifo and status to control fifo
	begin_command
	switchToControlMode
	printf '%s\n' "$cmd" > "$fifo_control"
	_escape_lines "$argument1"
	# end message with .
	_status="$escaped_lines.$nl"
	debug "Sending to fifo_control: ***$_status***"
	printf '%s' "$_status" > "$fifo_control"
	head -n 1 < "$fifo_reply" > /dev/null
	end_command
fi

if [ "$cmd" = "$cmd_msg_count" ]
then
	# output msg count
	begin_command
	switchToControlMode
	printf '%s\n' "$cmd" > "$fifo_control"
	head -n 1 < "$fifo_reply"
	end_command
fi

cancel_next_msg() {
	begin_command
	switchToControlMode
	printf '%s\n' "$cmd_cancel_next_msg" > "$fifo_control"
	head -n 1 < "$fifo_reply" > /dev/null
	end_command
}

if [ "$cmd" = "$cmd_next_msg" ]
then
	# output next msg
	# wait until no other --next-msg is waiting (opened only for reading, otherwise we wouldn't notice
	# the end of the connection)
	exec 6<"$fifo_messages"
	flock 6
	begin_command
	switchToControlMode
	printf '%s\n' "$cmd" > "$fifo_control"
	head -n 1 < "$fifo_reply" > /dev/null
	end_command
	# tell control_mode to not autoenter for next received message
	trap cancel_next_msg EXIT
	trap 'exit 1' INT TERM
	while true
	do
		debug "read from messages ($$)"
		if ! read -r line <&6
		then
			trap - EXIT
			echo "$0: connection lost" >&2
			exit 4
		fi
		if [ "$line" = "." ]
		then
			break
		fi
		if [ "${line:0:1}" = "." ]
		then
			printf '%s\n' "${line:1}"
		else
			printf '%s\n' "$line"
		fi
	done
	trap - EXIT INT TERM
fi

if [ "$cmd" = "$cmd_gen_pass" ]
then
	# prompts go to stderr, so that the output can be redirected to a file
	printf '%s' "Please enter your username: " >&2
	read -r username
	printf '%s' "Please enter your password: " >&2
	if [ -t 0 ] && stty -echo 2> /dev/null
	then
		trap 'stty echo' EXIT
		trap 'exit 1' INT TERM
		read -r password
		stty echo
		trap - EXIT INT TERM
		echo >&2
	else
		read -r password
	fi
	# base64 wraps long lines
	printf '\0%s\0%s' "$username" "$password" | base64 | tr -d '\n'
	echo
fi

if [ "$cmd" = "$cmd_disconnect" ]
then
	begin_command
	switchToControlMode
	printf '%s\n' "$cmd" > "$fifo_control"
fi

if [ "$cmd" = "" ]
then
	throwError 1 "no command given"
fi

