This is the successor of my (no longer available) code.google.com project.

I have imported the code.google.com versions as separate branches.


This program hasn't been tested very much.  If you notice some weird behaviour, please enable debugging.


Please look at [Session.md](Session.md) for an example on how to use the app version of this program.


You need ncat or netcat for the connection, but no other external library.

The client connects to port 5223 (TLS) of the domain in your jid and verifies the certificate.  Use `--ncat` if your server uses another host or port, for instance `--ncat "ncat --ssl-verify xmpp.example.org 5223"`.

The client pings the server every 60 seconds and exits if it doesn't answer, so that for instance [smart_restart.sh](src/smart_restart.sh) can reconnect.  Use `--keep-alive` (or `keep_alive=` in the simple version) to change the interval.


I implemented this client/bot to remote control my openwrt router.

Look at [bot_simple](src/simple/bot_simple.sh) or [bot](src/app/bot.sh) for examples.


shell-xmpp-client works in bash and in ash of busybox 1.28 (released in 2018) or later.  Older versions don't support `read -d`.  In other shells (for instance dash, which is /bin/sh of debian and ubuntu) it restarts itself with bash.


If you need another license (BSD, MIT,...) please contact me.


For https://npmjs.org/package/versiontag :
Version 2.0.0


Run `tests/run.sh` to test the app version against a fake server.  Set `TEST_SHELL="busybox sh"` to test with ash.
