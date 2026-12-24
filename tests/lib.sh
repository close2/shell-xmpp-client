# Helpers shared by all tests.  Sourced, not executed.
# shellcheck shell=sh
#
# TEST_SHELL selects the shell which runs the client, for instance
# TEST_SHELL="busybox sh".

TEST_SHELL=${TEST_SHELL:-bash}

# busybox before 1.30 needs »timeout -t seconds«
if ! timeout 1 true 2> /dev/null
then
	timeout() {
		_seconds=$1
		shift
		command timeout -t "$_seconds" "$@"
	}
fi

tests_dir=$(cd "$(dirname "$0")" && pwd)
src_dir=$tests_dir/../src
failures=0

work=$(mktemp -d)
mkfifo "$work/inject"
# keep the fifo open, so that single writes don't look like an EOF
exec 8<> "$work/inject"

# What a server sends during a successful login.
# shellcheck disable=SC2034
default_greeting='<stream:stream from="example.org" id="1" version="1.0"><stream:features><mechanisms/></stream:features><success/><stream:stream from="example.org" id="2" version="1.0"><stream:features><bind/></stream:features><iq type="result" id="bind1"><bind><jid>bot@example.org/console</jid></bind></iq>'

pass() {
	echo "  ok: $1"
}

fail() {
	echo "  FAILED: $1"
	failures=$((failures + 1))
}

# assert_eq description expected actual
assert_eq() {
	if [ "$2" = "$3" ]
	then
		pass "$1"
	else
		fail "$1"
		printf '    expected: »%s«\n    actual:   »%s«\n' "$2" "$3"
	fi
}

# assert_contains description needle haystack
assert_contains() {
	case "$3" in
		*"$2"*) pass "$1" ;;
		*)
			fail "$1"
			printf '    »%s«\n    not found in: »%s«\n' "$2" "$3"
			;;
	esac
}

# assert_not_contains description needle haystack
assert_not_contains() {
	case "$3" in
		*"$2"*)
			fail "$1"
			printf '    »%s«\n    found in: »%s«\n' "$2" "$3"
			;;
		*) pass "$1" ;;
	esac
}

# wait_for command [args...]: poll until command succeeds, at most ~5 seconds
wait_for() {
	_tries=0
	until "$@"
	do
		_tries=$((_tries + 1))
		[ "$_tries" -ge 50 ] && return 1
		sleep 0.1
	done
}

# run the client; never let a hanging client block the test suite
xmpp() {
	# TEST_SHELL may contain arguments
	# shellcheck disable=SC2086
	timeout 10 $TEST_SHELL "$src_dir/app/xmpp.sh" "$@"
}

sent() {
	cat "$work/sent" 2> /dev/null
}

sent_contains() {
	case "$(sent)" in
		*"$1"*) return 0 ;;
	esac
	return 1
}

# connect greeting [connect arguments...]; returns the exit code of --connect
connect() {
	printf '%s' "$1" > "$work/greeting"
	shift
	connect_output=$(xmpp --connect --jid bot@example.org --pass c2VjcmV0 \
		--ncat "sh '$tests_dir/fake_server.sh' '$work'" "$@") || return
	eval "$connect_output"
}

# send raw xml to the client
inject() {
	printf '%s' "$1" >&8
}

has_messages() {
	[ "$(xmpp --msg-count)" = "$1" ]
}

lose_connection() {
	kill "$(cat "$work/pid")" 2> /dev/null
}

# finish: clean up and report; has to be the last command of a test
finish() {
	if [ -p "${XMPP_SOCKET_LOOP:-}" ]
	then
		xmpp --disconnect > /dev/null 2>&1
		sleep 0.2
	fi
	[ -f "$work/pid" ] && lose_connection
	exec 8>&-
	rm -rf "$work"
	[ "$failures" -eq 0 ]
	exit
}
