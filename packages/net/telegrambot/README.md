# Openwrt Telegram Bot

Telegram bot for routers with OpenWrt. It answers commands from one chat
(`chat_id`) and leaves any other chat that writes to it.

## Commands

Built into the daemon:

  - `/start`, `/help`: the command list (every command below)
  - `/reboot`: reboot the router (refused in the first 180 s after boot)
  - `/wol <interface> <mac_address>`: wake on LAN (needs `etherwake`)
  - `/loc`: the GPS location of the modem (needs ModemManager, `mmcli`)

Plugins (`/usr/lib/telegrambot/plugins`, one script per command):

  - `/memory`: RAM info
  - `/uptime`: uptime and load
  - `/kernel`: `uname -a`
  - `/leases`: current DHCP leases
  - `/netstat`: TCP/UDP connections in state ESTABLISHED, CLOSED or TIME_WAIT
  - `/ifconfig <interface>`: one interface
  - `/ping <host>`: Up or Down
  - `/wanip`: the public IP address (asks resolver1.opendns.com)
  - `/wll_list`: wifi clients of wlan0 and wlan1 (needs `iw`)
  - `/wifi_list`: wifi interfaces, rate and quality (needs `iwinfo`)
  - `/swports_list`: switch port states (needs `swconfig`)
  - `/uci show [config]`, `/uci get <config.section.option>`: uci values;
    keys, passwords, passphrases, tokens, the SIM PIN, the VLESS URI and the user part
    of proxy URLs print as `***`
  - `/opkg update|list <pkg>|list-installed [<pkg>]|list-upgrade|install <pkg>|remove <pkg>|run-upgrade|help`:
    packages with opkg, or with apk on OpenWrt 25.12 and newer; on apk
    `run-upgrade` is refused (use LuCI Attended Sysupgrade or owut)
  - `/plugins`: the installed plugins
  - `/modeminfo`: modem status, installed with the modeminfo package

Any other executable `<name>.sh` in the plugins directory answers
`/<name>`; the words after the command are its arguments.

A reply longer than 4096 characters (the Telegram limit of one message)
arrives in several messages, at most 10: the 10th ends with
"... output truncated after 10 messages" and the rest is not sent. The
messages go out 1 s apart; when Telegram answers a rate limit (429), the
bot waits the time it asks for (at most 60 s) and sends the message again,
up to 3 tries. A reply Telegram refuses as Markdown is sent
again as plain text.

## Installation

The package depends on `curl` and `ca-bundle`. Install it with
`apk add telegrambot` (OpenWrt 25.12 and newer) or
`opkg update && opkg install telegrambot`.

1. Get your chat_id, for example from the bot @get_id_bot.
2. Create a bot with @BotFather (/newbot) and copy the token it returns
   ("Use this token to access the HTTP API").
3. Set both in `/etc/config/telegrambot` and start the service:

```sh
uci set telegrambot.config.bot_token='[PUT YOUR BOT TOKEN HERE]'
uci set telegrambot.config.chat_id='[PUT YOUR CHAT ID HERE]'
uci commit telegrambot
/etc/init.d/telegrambot restart
```

## Options

Section `telegrambot.config` (type `telegram_bot`):

| Option | Default | Meaning |
| --- | --- | --- |
| `bot_token` | (none) | bot token from @BotFather; the bot does not start without it |
| `chat_id` | (none) | the only chat the bot answers |
| `enabled` | on | `0` stops the bot |
| `server` | `https://api.telegram.org` | Bot API server |
| `timeout` | `30` | long poll timeout of getUpdates, seconds |
| `polling_time` | `1` | pause between two polls, seconds |
| `plugins` | `/usr/lib/telegrambot/plugins` | plugins directory |
| `log_file` | `/dev/null` | file that gets the Bot API answer of the last message sent |

The config file holds the bot token and is installed readable by root
only.
