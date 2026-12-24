# shell-xmpp-client

An XMPP (Jabber) client written in shell script.  It works in bash and in the ash of busybox.

I implemented this client/bot to remote control my openwrt router.


## Requirements

* bash, or ash of busybox 1.28 (released in 2018) or later.  Older versions don't support `read -d`.  In other shells (for instance dash, which is `/bin/sh` of debian and ubuntu) the scripts restart themselves with bash.
* `ncat` (part of nmap) with TLS support for the connection.  Any other command which connects stdin and stdout to the server with TLS works as well, see `--ncat`.
* `flock`, if you want to run several commands of the app version at the same time.  It is optional and usually part of busybox.


## Two versions

* [src/app/xmpp.sh](src/app/xmpp.sh) runs in the background.  You control it by calling it again with a command, for instance `--msg` or `--next-msg`.  [bot.sh](src/app/bot.sh) is an example.
* [src/simple/xmpp_simple.sh](src/simple/xmpp_simple.sh) is included by your script, which provides functions for incoming messages.  [bot_simple.sh](src/simple/bot_simple.sh) is an example.

Both use [src/lib/_xmpp.sh](src/lib/_xmpp.sh).


## Quick start

Store your login data in a file which only you can read:

```sh
(umask 077; src/app/xmpp.sh --generate-password > pass)
```

The username is usually the part of your jid before the `@` (some servers want the complete jid).  The file is only encoded, not encrypted.

Then connect, send and receive messages:

```sh
eval "$(src/app/xmpp.sh --connect --jid bot@example.org --pass-file pass)"
src/app/xmpp.sh --msg you@example.org "hi there"
src/app/xmpp.sh --next-msg      # waits for the next message, the first line is the sender
src/app/xmpp.sh --disconnect
```

`--connect` waits until the login has finished.  If it fails, it prints the reason and exits with code 4.

`src/app/xmpp.sh --help` lists all commands and options.  [Session.md](Session.md) shows a complete session.


## Connection

The client connects to port 5223 (TLS) of the domain in your jid and verifies the certificate.  STARTTLS (port 5222) is not supported.  Use `--ncat` (or `ncat=` in the simple version) if your server uses another host or port:

```sh
--ncat "ncat --ssl-verify xmpp.example.org 5223"
```

Add `--ssl-trustfile file.pem` if the certificate is not signed by a well-known authority.  Don't use `--ssl` without `-verify`: somebody else could then read your password.

The client pings the server every 60 seconds and exits if it doesn't answer.  Use `--keep-alive` (or `keep_alive=` in the simple version) to change the interval, 0 disables it.  Once the connection is lost, all commands fail with exit code 4.


## Bots

Change `JID`, `PASS_FILE` and `OWNER` at the beginning of the example bots.  Only `OWNER` may stop the bot by sending "disconnect".

[smart_restart.sh](src/smart_restart.sh) restarts a bot whenever it exits, for instance after a lost connection (but also after "disconnect"):

```sh
src/smart_restart.sh src/app/bot.sh
```


## Problems

If you notice some weird behaviour, please enable debugging with `--debug-file file` or the environment variable `XMPP_DEBUG_FILE`.  The file contains all your messages, but not your password.  Don't put it into `/tmp`.


## Upgrading from 2.0.0

* The default server is no longer `talk.google.com`, but the domain of your jid.
* Replace `--ssl` with `--ssl-verify` in your own `--ncat` commands.
* The example bots only obey "disconnect" from `OWNER`.
* `--connect` waits for the login and fails with exit code 4 if it isn't successful.
* All other commands fail with exit code 4 if there is no connection.  A loop around `--next-msg` should check this.
* Errors and the prompts of `--generate-password` are written to stderr.
* If you write to the loop fifo yourself, send `\a>` instead of `\a` to enter control mode.
* Busybox older than 1.28 is not supported.
* Debug files of older versions contain your password.  Please delete them.


## Tests

`tests/run.sh` tests the scripts against a fake server.  Set `TEST_SHELL="busybox sh"` to test with ash.


## History and license

This is the successor of my (no longer available) code.google.com project.  I have imported the code.google.com versions as separate branches.

The license is the [GPL 3](license.md).  If you need another license (BSD, MIT,...) please contact me.


For https://npmjs.org/package/versiontag :
Version 3.0.0
