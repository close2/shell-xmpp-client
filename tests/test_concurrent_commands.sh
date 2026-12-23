#!/bin/sh
# Commands which are used at the same time, for instance by a bot and a cron job.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

connect "$default_greeting"
wait_for sent_contains '<presence/>' || fail "login did not finish"

# starts --next-msg in the background, its output is written to $work/$1
next_msg() {
	xmpp --next-msg > "$work/$1" 2>&1 &
	sleep 0.5
}

next_msg waiting
waiting=$!
assert_eq "--msg-count while --next-msg is waiting" 0 "$(xmpp --msg-count)"
xmpp --msg a@example.org "during"
wait_for sent_contains 'during</body>'
assert_contains "--msg while --next-msg is waiting" '<body>during</body>' "$(sent)"
inject '<message from="a@example.org"><body>hi</body></message>'
wait "$waiting"
assert_eq "--next-msg still receives the message" 'a@example.org
hi' "$(cat "$work/waiting")"

next_msg first
first=$!
next_msg second
second=$!
inject '<message from="a@example.org"><body>1</body></message><message from="a@example.org"><body>2</body></message>'
wait "$first" "$second"
assert_eq "every --next-msg receives one message" 'a@example.org
1
a@example.org
2' "$(cat "$work/first" "$work/second")"

next_msg killed
pkill -TERM -P "$!" 2> /dev/null || kill "$!"
sleep 0.5
inject '<message from="a@example.org"><body>not lost</body></message>'
assert_eq "a killed --next-msg does not lose messages" 'a@example.org
not lost' "$(xmpp --next-msg)"

commands=
for i in 1 2 3 4 5 6 7 8 9 10
do
	xmpp --msg "user$i@example.org" "text$i" &
	commands="$commands $!"
done
# shellcheck disable=SC2086
wait $commands
sleep 0.2
assert_eq "sends all messages of concurrent commands" 10 \
	"$(sent | grep -o '<message to="user[0-9]*@example.org" type="chat"><body>text[0-9]*</body></message>' | wc -l | tr -d ' ')"
assert_eq "still works afterwards" 0 "$(xmpp --msg-count)"

finish
