#!/bin/sh
# Wrong arguments have to be reported on stderr.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

# fails_with description error arguments...
fails_with() {
	description=$1
	error=$2
	shift 2
	output=$(xmpp "$@" 2> "$work/stderr")
	assert_eq "$description: exit code" 1 $?
	assert_eq "$description: nothing on stdout" "" "$output"
	assert_contains "$description: error" "$error" "$(cat "$work/stderr")"
}

fails_with "no arguments" "no command given"
fails_with "missing value" "--jid: missing argument" --connect --jid
fails_with "missing message" "--msg: missing argument" --msg a@example.org
fails_with "invalid interval" "--keep-alive: not a number" --connect --keep-alive 1m
fails_with "unknown option" "unparseable option --unknown" --unknown
fails_with "missing jid and password" "jid not provided
password not provided" --connect
fails_with "missing password file" "does_not_exist" --connect --jid a@example.org --pass-file "$work/does_not_exist"

assert_contains "--help prints usage to stdout" "USAGE:" "$(xmpp --help)"

finish
