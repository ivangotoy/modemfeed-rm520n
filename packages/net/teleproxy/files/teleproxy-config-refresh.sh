#!/bin/sh

# teleproxy config updater
# by koshev-msk 2026

URL=https://core.telegram.org/
DIR=/etc/teleproxy

command -v curl > /dev/null || { echo "Error. cURL not found."; exit 1; }

[ -d "$DIR" ] || mkdir -p "$DIR"

# Private download dir on the same filesystem as the configs, removed on exit
umask 077
TMP=$(mktemp -d "$DIR/.refresh.XXXXXX") || exit 1
trap 'rm -rf "$TMP"' EXIT
trap 'exit 1' INT TERM HUP

# curl config quoting: backslash and double quote are escaped
cfg_quote() {
	printf '"%s"' "$(printf '%s' "$1" | sed 's/[\\"]/\\&/g')"
}

# Check proxy connection; credentials go into a 0600 curl config, not argv
: > "$TMP/curlrc"
SOCKS_PROXY=$(uci -q get teleproxy.default.socks)
if [ -n "$SOCKS_PROXY" ]; then
	# Check authentication proxy
	SOCKS_AUTH=$(uci -q get teleproxy.default.socks_auth)
	if [ -n "$SOCKS_AUTH" ]; then
		echo "proxy = $(cfg_quote "socks5://$SOCKS_PROXY")" >> "$TMP/curlrc"
		echo "proxy-user = $(cfg_quote "$SOCKS_AUTH")" >> "$TMP/curlrc"
	else
		echo "proxy = $(cfg_quote "socks://$SOCKS_PROXY")" >> "$TMP/curlrc"
	fi
fi

# fetch NAME PATH: download into the private dir; HTTP errors and empty
# answers count as failure
fetch() {
	curl -K "$TMP/curlrc" -f -s --connect-timeout 20 --max-time 60 "$URL/$2" -o "$TMP/$1" && [ -s "$TMP/$1" ]
}

# install NAME: replace $DIR/NAME atomically if the content changed. An
# existing file keeps its mode; a new one gets 0644 as with the former cp.
install_cfg() {
	new=$(sha256sum "$TMP/$1" | awk '{print $1}')
	old=
	[ -f "$DIR/$1" ] && old=$(sha256sum "$DIR/$1" | awk '{print $1}')
	[ "$new" = "$old" ] && return 0
	if [ -f "$DIR/$1" ]; then
		cp -p "$DIR/$1" "$TMP/$1.install" && cat "$TMP/$1" > "$TMP/$1.install"
	else
		cp "$TMP/$1" "$TMP/$1.install" && chmod 644 "$TMP/$1.install"
	fi && mv -f "$TMP/$1.install" "$DIR/$1"
}

rc=0
for f in "cidr.txt cidr.txt" "proxy-multi.conf getProxyConfig" "aes-secret getProxySecret"; do
	name=${f%% *}
	if fetch "$name" "${f#* }"; then
		install_cfg "$name" || rc=1
	else
		echo "Error. Download of $name failed, keeping the current file."
		rc=1
	fi
done
exit $rc
