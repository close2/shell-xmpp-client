#!/bin/sh
# The example bots: reply to everybody, but only the owner may stop them.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

# The bots look for the other scripts and the password next to themselves.
cp -R "$src_dir" "$work/src"
echo c2VjcmV0 > "$work/src/app/pass"
echo c2VjcmV0 > "$work/src/simple/pass"

# replace ncat with the fake server
mkdir "$work/bin"
cat > "$work/bin/ncat" <<END
#!/bin/sh
exec sh "$tests_dir/fake_server.sh" "$work"
END
chmod +x "$work/bin/ncat"
export PATH="$work/bin:$PATH"

has_exited() {
	! kill -0 "$bot" 2> /dev/null
}

for script in app/bot.sh simple/bot_simple.sh
do
	printf '%s' "$default_greeting" > "$work/greeting"
	rm -f "$work/sent"
	# shellcheck disable=SC2086 # TEST_SHELL may contain arguments
	timeout 30 $TEST_SHELL "$work/src/$script" > /dev/null 2>&1 &
	bot=$!
	wait_for sent_contains '<presence/>' || fail "$script: login did not finish"

	inject '<message from="a@example.org/x"><body>/* 1</body></message>'
	wait_for sent_contains '/* 1</body>'
	assert_contains "$script replies" '<message to="a@example.org/x" type="chat"><body>I can say that too' "$(sent)"
	inject '<message from="you@example.org.evil.org/x"><body>disconnect</body></message>'
	wait_for sent_contains 'disconnect</body>'
	assert_contains "$script ignores disconnect of others" 'disconnect</body>' "$(sent)"
	inject '<message from="you@example.org/x"><body>disconnect</body></message>'
	wait_for has_exited
	has_exited
	assert_eq "$script exits when the owner disconnects" 0 $?
	kill "$bot" 2> /dev/null
	lose_connection
	sleep 0.3
done

finish
