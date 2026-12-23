#!/bin/sh
# Stands in for "ncat --ssl host port" in the tests.
#
# Usage: fake_server.sh dir
#   dir/greeting  sent to the client right away
#   dir/inject    fifo; everything written to it is forwarded to the client
#   dir/sent      receives everything the client sends
#   dir/pid       our pid; kill it to simulate a lost connection
#
# Exits, like a real server would, when the client closes its side.

dir=$1
echo $$ > "$dir/pid"

# background jobs get /dev/null as stdin, so keep the real one on another fd
exec 4<&0
cat "$dir/greeting"
cat < "$dir/inject" &
feeder=$!
cat <&4 > "$dir/sent" &
reader=$!

trap 'kill "$feeder" "$reader" 2> /dev/null' EXIT
trap 'exit 0' TERM
wait "$reader"
