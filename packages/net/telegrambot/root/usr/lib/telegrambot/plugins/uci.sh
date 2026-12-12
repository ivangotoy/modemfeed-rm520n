#!/bin/sh
# parameters typed in the chat are data: no pathname expansion
set -f

ACTION=$1
VARIABLE=$2

# mask MODE [NAME]: the uci output on stdin with secrets as ***. A value
# whose option name is key, key1-key4, password, passwd, passphrase, psk,
# secret, token, pin or pincode, or ends in "_" and one of them (private_key,
# sae_password, bot_token, ssh_passphrase), or is uri, socks_auth or
# auth_socks is hidden; in any other
# value the user name and password of a URL (the text between the scheme's
# "//" and the last "@" of the word) are, and in a proxy option also one without a scheme
# (user:pass@host). MODE show reads "name=value" lines, MODE get the value
# of the uci name NAME.
mask() {
	awk -v mode="$1" -v name="$2" -v q="'" '
	function option(n,  p, k) {
		k = split(n, p, ".")
		return k < 3 ? "" : p[k]
	}
	function secret(o) {
		return o ~ /^(key[1-4]?|password|passwd|passphrase|psk|secret|token|pin|pincode|uri|socks_auth|auth_socks)$/ ||
			o ~ /_(key|password|passwd|passphrase|psk|secret|token|pin|pincode)$/
	}
	function nouser(v, o,  out, m) {
		if (o ~ /^(.*_)?proxy$/ && !index(v, "://") && match(v, "^" q "?[^ " q "]*@")) {
			m = substr(v, 1, 1) == q ? q : ""
			v = m "***@" substr(v, RLENGTH + 1)
		}
		out = ""
		while (match(v, "[A-Za-z][A-Za-z0-9+.-]*://[^ " q "]*@")) {
			m = substr(v, RSTART, RLENGTH)
			out = out substr(v, 1, RSTART - 1) substr(m, 1, index(m, "://") + 2) "***@"
			v = substr(v, RSTART + RLENGTH)
		}
		return out v
	}
	mode == "get" { o = option(name); print secret(o) ? "***" : nouser($0, o); next }
	{
		i = index($0, "=")
		o = i ? option(substr($0, 1, i - 1)) : ""
		if (i && secret(o)) print substr($0, 1, i) q "***" q
		else if (i) print substr($0, 1, i) nouser(substr($0, i + 1), o)
		else print
	}'
}

case ${ACTION} in
	show) echo -en "\`\`\`$(uci show ${VARIABLE} | mask show)\`\`\`" :;;
	get) echo -en " \`\`\`$(uci -q get ${VARIABLE} | mask get "${VARIABLE}")\`\`\`" :;;
	*) echo -en " Usage: */uci {show|get} [section]*" ;;
esac
