#!/bin/sh
# Tests for shell code of other packages in this feed. The code under test is
# cut out of the shipped scripts (a function or a block between two marker
# lines) and run with PATH limited to tests/stubs plus a few text tools.
# Usage: sh tests/scripts.sh   (exit status 1 on any failure)

set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
SH=$(command -v sh)
WORK=$(mktemp -d) || exit 2
trap 'rm -rf "$WORK"' EXIT INT TERM
pass=0
fail=0
CASE=

mkdir "$WORK/bin"
cp "$TOP"/tests/stubs/* "$WORK/bin/"
for t in awk cat grep mv rm sed; do
	p=$(command -v "$t") || continue
	case "$p" in /*) ln -s "$p" "$WORK/bin/$t" ;; esac
done

ok() {
	if [ "$2" = "$3" ]; then
		pass=$((pass + 1))
	else
		fail=$((fail + 1))
		echo "FAIL $CASE: $1: expected '$3', got '$2'"
	fi
}

# extract FILE START_REGEX END_REGEX: print the lines from START to END
extract() {
	awk -v s="$2" -v e="$3" '$0 ~ s { on = 1 } on { print } on && $0 ~ e { exit }' "$TOP/$1"
}

# run_extract CODE_FILE AFTER: run the extracted code, then the AFTER commands
run_extract() {
	env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" \
		"$SH" -c ". \"\$1\"; $2" sh "$1" > "$WORK/out" 2> "$WORK/err"
}

new_case() {
	CASE=$1
	: > "$WORK/uci"
	: > "$WORK/log"
	rm -f "$WORK/injected"
}

# telegrambot reads its options with a uci loop at the top of the daemon.
new_case telegrambot-options
extract packages/net/telegrambot/root/usr/lib/telegrambot/telegrambot '^for v in bot_token' '^done' > "$WORK/code"
cat >> "$WORK/uci" << EOF
telegrambot.@telegram_bot[0].bot_token=123456:example-token
telegrambot.@telegram_bot[0].chat_id=1000
telegrambot.@telegram_bot[0].enabled=1
telegrambot.@telegram_bot[0].plugins=/usr/lib/telegrambot/plugins;echo injected > $WORK/injected
EOF
run_extract "$WORK/code" 'echo "$enabled|$chat_id|$bot_token"'
ok "options read" "$(cat "$WORK/out")" "1|1000|123456:example-token"
ok "uci value executed" "$(cat "$WORK/injected" 2> /dev/null)" ""

# ssw_track.sh get_vars
new_case ssw-get-vars
extract packages/net/ssw/root/usr/share/ssw_track.sh '^get_vars[(][)]' '^}' > "$WORK/code"
cat >> "$WORK/uci" << EOF
ssw.failover.enable=1
ssw.failover.apn1=internet;echo injected > $WORK/injected
ssw.modem.gpio=gpio5
ssw.sim.value=1;echo injected > $WORK/injected
EOF
run_extract "$WORK/code" 'get_vars; echo "$enable|$interval|$modem_gpio|$apn1"'
ok "options read" "$(cat "$WORK/out")" "1|60|gpio5|internet;echo injected > $WORK/injected"
ok "uci value executed" "$(cat "$WORK/injected" 2> /dev/null)" ""

# luci-app-smstools3 msg_control delete: rpcd runs it as root with a file
# name from the browser; it must stay inside the spool directories.
new_case msg-control-delete
sed "s#/var/spool/sms#$WORK/spool/sms#g" \
	"$TOP/luci/applications/luci-app-smstools3/root/usr/bin/msg_control" > "$WORK/msg_control"
mkdir -p "$WORK/spool/sms/incoming" "$WORK/spool/sms/sent"
: > "$WORK/spool/sms/incoming/GSM1.example"
: > "$WORK/victim"
env -i PATH="$WORK/bin" "$SH" "$WORK/msg_control" delete ../../../victim
ok "file outside the spool kept" "$([ -f "$WORK/victim" ] && echo kept)" kept
env -i PATH="$WORK/bin" "$SH" "$WORK/msg_control" delete GSM1.example
ok "message deleted" "$([ -f "$WORK/spool/sms/incoming/GSM1.example" ] || echo deleted)" deleted

# telegrambot: a message whose entities list several bot_command lines must
# still be recognised as a command (unquoted [ $(...) != "" ] broke on it).
new_case telegrambot-command-check
{
	printf '%s\n' "is_a_cmd='\"type\":\"bot_command\"
\"type\":\"bot_command\"'"
	grep -m 1 'grep "bot_command"' "$TOP/packages/net/telegrambot/root/usr/lib/telegrambot/telegrambot"
	printf '%s\n' 'echo command' 'else' 'echo text' 'fi'
} > "$WORK/code"
run_extract "$WORK/code" ''
ok "two bot_command entities" "$(cat "$WORK/out")" command

# luci-app-atinout helper: the AT command reaches atinout unchanged; "*" in
# a command such as AT*CNTI=0 is not glob-expanded against the cwd.
new_case atinout-helper
mkdir -p "$WORK/bin2" "$WORK/cwd"
printf '#!/bin/sh\ncat > "$STUB_LOG.stdin"\necho "atinout $*" >> "$STUB_LOG"\n' > "$WORK/bin2/atinout"
chmod 755 "$WORK/bin2/atinout"
: > "$WORK/cwd/AT-example-CNTI=0"
(cd "$WORK/cwd" && env -i PATH="$WORK/bin2:$WORK/bin" STUB_LOG="$WORK/log" "$SH" \
	"$TOP/luci/applications/luci-app-atinout/root/usr/bin/luci-app-atinout" 'AT*CNTI=0' /dev/ttyUSB2)
ok "AT command sent" "$(cat "$WORK/log.stdin")" 'AT*CNTI=0'
ok "atinout arguments" "$(cat "$WORK/log")" 'atinout - /dev/ttyUSB2 -'

# luci-app-smstools3 smscommand.sh: a command section with an empty command
# must not fire on every SMS, and the sender must equal a root phone number
# as a string (numerically 0100200300 equals 100200300).
sms_event() { # FROM BODY
	printf 'From: %s\nModem: GSM1\nSent: 26-11-14 10:00:00\n\n%s\n' "$1" "$2" > "$WORK/sms"
	env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" \
		"$TOP/luci/applications/luci-app-smstools3/root/usr/share/luci-app-smstools3/smscommand.sh" \
		RECEIVED "$WORK/sms" 2> /dev/null
}
new_case smscommand
cat >> "$WORK/uci" << 'END'
smstools3.@root_phone[0].phone=100200300
smstools3.@command[0]=command
smstools3.@command[0].exec=echo ran-empty-command
smstools3.@command[1]=command
smstools3.@command[1].command=status
smstools3.@command[1].exec=echo ran-status
END
ok "plain SMS from root phone" "$(sms_event 100200300 'hello')" ""
ok "command SMS from root phone" "$(sms_event 100200300 'status please')" "ran-status"
ok "command SMS from 0100200300" "$(sms_event 0100200300 'status')" ""

echo "other script tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
