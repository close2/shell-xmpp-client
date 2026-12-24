#!/bin/sh
# Without --ncat we connect to the domain of the jid and verify the certificate.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

# a fake ncat, which stores its arguments
mkdir "$work/bin"
cat > "$work/bin/ncat" <<END
#!/bin/sh
echo "\$*" > "$work/ncat_arguments"
END
chmod +x "$work/bin/ncat"
PATH="$work/bin:$PATH"

# connects jid; prints the arguments of ncat
arguments_for() {
	rm -f "$work/ncat_arguments"
	xmpp --connect --jid "$1" --pass x > /dev/null 2>&1
	# the login fails (4), because our ncat isn't connected to a server
	[ $? -eq 4 ] || return 1
	wait_for test -s "$work/ncat_arguments"
	cat "$work/ncat_arguments"
}

assert_eq "uses the domain of the jid" "--ssl-verify example.org 5223" "$(arguments_for bot@example.org)"
assert_eq "ignores the resource" "--ssl-verify example.org 5223" "$(arguments_for bot@example.org/x)"

arguments_for "bot@example.org; touch $work/injected" > /dev/null
assert_eq "rejects invalid domains" 1 $?
[ ! -e "$work/injected" ]
assert_eq "does not execute the jid" 0 $?

finish
