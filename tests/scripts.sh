#!/bin/sh
# Tests for shell code of other packages in this feed. The code under test is
# cut out of the shipped scripts (a function or a block between two marker
# lines) and run with PATH limited to tests/stubs plus a few text tools.
# The microdns C source is not compiled here; two cases check its shape.
# Feed patches are checked for well-formed hunks (tests/lib/patch-hunks.awk).
# Patched C code that is not compiled here is checked from the patch text.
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
for t in awk cat chmod cp grep hexdump ls mkdir mktemp mv rm sed sha256sum tr; do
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

# Feed patches (every file in a patches/ dir): every hunk has the line
# counts its @@ header states (a
# hand-edited or regenerated patch with a short or long hunk does not
# apply). The patches are not applied here: that needs the package sources.
new_case patch-hunks
ok "hunks with wrong line counts" "$(find "$TOP/packages" "$TOP/luci" -path '*/patches/*' -type f | sort | while IFS= read -r p; do
	awk -f "$TOP/tests/lib/patch-hunks.awk" "$p"
done | sed "s#$TOP/##g")" ""

# LuCI translations (every .po file): each msgid has a quoted msgstr, no
# msgid is given twice and no backslash escape po2lmo keeps (a lost msgstr
# quote, a doubled msgid line or "\<" in a msgid left the translation out
# of the page; tests/lib/po-check.awk)
new_case po-entries
ok "po entries po2lmo loses" "$(find "$TOP/luci" -name '*.po' -type f | sort | while IFS= read -r p; do
	awk -f "$TOP/tests/lib/po-check.awk" "$p"
done | sed "s#$TOP/##g")" ""
# the msgid of each string below is the text the view passes to _() (a
# stray quote, an older or reworded text left the translation off the
# page); "=" compares the whole string, "^" its start
ok "translations keyed to a text the view does not ask for" "$(while IFS='|' read -r how po js s; do
	if [ "$how" = = ]; then
		n=$(grep -cF -e "_('$s')" -e "_(\"$s\")" "$TOP/luci/applications/$js"); m=$(grep -cxF "msgid \"$s\"" "$TOP/luci/applications/$po")
	else
		n=$(grep -cF -e "_('$s" -e "_(\"$s" "$TOP/luci/applications/$js"); m=$(grep -cF "msgid \"$s" "$TOP/luci/applications/$po")
	fi
	[ "$n" -ge 1 ] && [ "$m" = 1 ] || echo "$po: $s"
done <<'EOF'
=|luci-app-cellled/po/ru/cellled.po|luci-app-cellled/htdocs/luci-static/resources/view/cellled.js|Select Data service
=|luci-app-smstools3/po/ru/smstools3.po|luci-app-smstools3/htdocs/luci-static/resources/view/smstools3/send.js|User interface for sending SMS via smsd.
^|luci-app-smstools3/po/zh_Hans/smstools3.po|luci-app-smstools3/htdocs/luci-static/resources/view/smstools3/script.js|Edit smstools3 user script. Add user actions for incoming
=|luci-app-ttl/po/ru/ttl.po|luci-app-ttl/htdocs/luci-static/resources/view/firewall/ttl.js|In Method proxy Proxy server must be configured in transparent mode.<br />Default on lan ipaddress interface and port 3128 tcp.<br />Disable masquerade recommended.
=|luci-app-ttl/po/ru/ttl.po|luci-app-ttl/htdocs/luci-static/resources/view/firewall/ttl.js|TTL or Proxy
=|luci-app-atinout/po/zh_Hans/atinout.po|luci-app-atinout/htdocs/luci-static/resources/view/modem/atcommands.js|Please select a port for communication with the modem
=|luci-app-mmconfig/po/zh_Hans/mmconfig.po|luci-app-mmconfig/htdocs/luci-static/resources/view/modem/bands.js|Network Mode
=|luci-app-modeminfo/po/zh_Hans/modeminfo.po|luci-app-modeminfo/htdocs/luci-static/resources/view/modem/hw.js|Hardware and sim-card info.
^|luci-app-atinout/po/zh_Hans/atinout.po|luci-app-atinout/htdocs/luci-static/resources/view/modem/atconfig.js|Each line must have the following format: <code>AT command description;AT+COMMAND</code>.
=|luci-app-smstools3/po/zh_Hans/smstools3.po|luci-app-smstools3/htdocs/luci-static/resources/view/smstools3/in.js|Remove All SMS
EOF
)" ""

# patch_added PATCH PATH: the "+" lines of the PATH hunks in PATCH (for a
# "new file" diff: the file), for checks of patched C code that is not
# compiled here
patch_added() {
	awk -v f="+++ b/$2" '$0 == f { on = 1; next } on && /^(diff --git |-- $)/ { exit } on && /^[+]/ { print substr($0, 2) }' "$TOP/$1"
}
# fn_body FILE NAME: the lines of the C function NAME (from its "NAME(" line
# to the first "}" in column 1)
fn_body() {
	awk -v n="$2" 'index($0, n "(") && $0 !~ /;$/ && !on { on = 1 } on { print } on && /^}/ { exit }' "$1"
}

# accel-ppp log targets (patches/0009, CVE-2026-123205, not compiled here):
# a log line assembled from many calls is capped at LOG_MAX_SIZE in
# do_log(), and the tcp, syslog and pgsql targets copy it with
# log_unpack_msg(), which writes at most the size it is given (each copied
# the whole chunk list into a fixed size buffer).
new_case accel-ppp-log-bound
PA=packages/net/accel-ppp/patches/0009-log-bound-log-lines-CVE-2026-123205.patch
ok "line capped in do_log" "$(patch_added $PA accel-pppd/log.c | grep -c -e 'room = LOG_MAX_SIZE - 1 - cur_msg->len;' -e 'len = min(chunk->len, size - pos);' || :)" 2
ok "targets copy with log_unpack_msg" "$(for f in log_tcp log_syslog log_pgsql; do patch_added $PA accel-pppd/logs/$f.c | grep -c 'log_unpack_msg(msg, ' || :; done | tr '\n' ' ')" "1 1 1 "

# 3proxy mbedTLS backend (patches/0002, not compiled here): a TLS setup
# failure of a service refuses its connections; it never carries them in
# plain text. ssl_filter_open sets "failed" first and clears it only right
# before its last return; no line turns a mode off; ssl_filter_client
# refuses before it makes the connection state.
new_case 3proxy-mbedtls-fail-closed
P3=packages/net/3proxy/patches/0002-add-support-mbedtls.patch
patch_added $P3 src/ssl_mbedtls.c > "$WORK/ssl_mbedtls.c"
fn_body "$WORK/ssl_mbedtls.c" ssl_filter_open > "$WORK/fopen"
fn_body "$WORK/ssl_mbedtls.c" ssl_filter_client > "$WORK/fclient"
ok "failed set once, first after the calloc check" "$(awk '/^  if \(!sc\)$/ { a = NR } /sc->failed = 1;/ { b = NR } END { print (b > a && b - a <= 4) }' "$WORK/fopen")|$(grep -c 'sc->failed = 1;' "$WORK/fopen")" "1|1"
ok "failed cleared once, right before the last return" "$(grep -c 'sc->failed = 0;' "$WORK/fopen")|$(tail -n 3 "$WORK/fopen" | tr -d '\n')" "1|  sc->failed = 0;  return sc;}"
ok "lines turning a mode off" "$(grep -c -E 'sc->(mitm|cli|serv)( = [a-z>-]+)* = 0' "$WORK/fopen")" 0
ok "refused before the state is made" "$(awk '/->failed\)/ { f = NR } /calloc\(/ { c = NR } END { print (f && c > f) }' "$WORK/fclient")|$(grep -c 'return REJECT;' "$WORK/fclient")" "1|3"
ok "failed field" "$(grep -c '^+    int failed;' "$TOP/$P3")" 1
# every setup failure in ssl_filter_open says why on stderr: each early
# "return sc;" has an fprintf in the three lines before it
new_case 3proxy-mbedtls-errors
ok "silent setup failures" "$(awk '{ l[NR] = $0 } END { for (i = 1; i <= NR; i++) if (l[i] ~ /^ +return sc;$/ && i + 1 < NR && l[i - 1] l[i - 2] l[i - 3] !~ /fprintf\(stderr/) printf "%d ", i }' "$WORK/fopen")" ""
# the per-connection MITM config is freed with its connection, after the
# ssl context that uses it; conn->ctx is set for that config only
new_case 3proxy-mbedtls-conn-ctx
patch_added $P3 src/ssllib.c > "$WORK/ssllib-added"
ok "config freed after the ssl context" "$(awk '/free\(conn->ssl\);/ { s = NR } /mbedtls_ssl_config_free\(conn->ctx\);/ { c = NR } /free\(conn->ctx\);/ { f = NR } END { print (s && c > s && f > c) }' "$WORK/ssllib-added")" 1
ok "conn->ctx assignments" "$(grep -c -e '->ctx = ' "$WORK/ssl_mbedtls.c")|$(grep -c '((ssl_conn \*)conn)->ctx = tmp;' "$WORK/ssl_mbedtls.c")" "1|1"
# CA chains are loaded once into a chain of their own and kept only when
# complete (MITM connections used to append to the shared chain); the MITM
# server side is prepared in ssl_filter_open before any connection;
# strtok_r, not strtok (worker threads of other services run meanwhile)
new_case 3proxy-mbedtls-shared-config
fn_body "$WORK/ssl_mbedtls.c" configure_ctx > "$WORK/cfgctx"
ok "CA loaded into the shared chain" "$(grep -c 'load_ca(config->' "$WORK/cfgctx")" 0
ok "CA chains kept once complete" "$(grep -c -e '^        config->client_ca_chain = chain;$' -e '^        config->server_ca_chain = chain;$' "$WORK/cfgctx")" 2
ok "strtok" "$(grep -c 'strtok(' "$WORK/ssl_mbedtls.c")|$(grep -c 'strtok_r(' "$WORK/ssl_mbedtls.c")" "0|2"
ok "MITM server side prepared at open" "$(awk '/configure_ctx\(&probe, sc, MBEDTLS_SSL_IS_SERVER, NULL, NULL\);/ { p = NR } /mbedtls_ssl_config_free\(&probe\);/ && p == NR - 1 { f = NR } /^    sc->mitm = 1;$/ { m = NR } END { print (p && f && m > f) }' "$WORK/fopen")" 1
# MITM certificate cache: the file name is built only when it fits
# cache_name (a long ssl_certcache wrote ".pem" past it), and both the
# read and the write of the cache file use that check
new_case 3proxy-mbedtls-cache-name
ok "name built past the buffer" "$(grep -c 'q += snprintf' "$WORK/ssllib-added")" 0
ok "name length checked" "$(grep -c 'strlen(config->certcache) + 32 + sizeof(".pem") <= sizeof(cache_name);' "$WORK/ssllib-added")" 1
ok "cache read and write behind the check" "$(grep -c -e '^	if(use_cache){$' -e '^	if(use_cache){ FILE \*f = fopen(cache_name, "wb");' "$WORK/ssllib-added")|$(grep -c 'if(config->certcache)' "$WORK/ssllib-added")" "2|0"
# ssl_copy_cert prints the whole subject and issuer DN; 256 bytes
# (MBEDTLS_X509_MAX_DN_NAME_SIZE, the limit of one DN entry, mbedtls
# x509.h:201) made mbedtls_x509_dn_gets fail for longer DNs (unknown OIDs
# print as hex, non-ASCII bytes as \XX), and that site got no certificate
new_case 3proxy-mbedtls-dn-size
ok "DN buffers sized for one entry|1024-byte buffers" "$(fn_body "$WORK/ssllib-added" ssl_copy_cert | grep -c 'MBEDTLS_X509_MAX_DN_NAME_SIZE\]')|$(fn_body "$WORK/ssllib-added" ssl_copy_cert | grep -c '^	char subject\[1024\], issuer\[1024\];$')" "0|1"

# the issuer of a generated certificate is the CA subject with its string
# types and every attribute (the name rebuilt from the printed DN had
# UTF8String values and one value per repeated attribute, so the issuer was
# not byte-equal to the CA subject and Go crypto/x509 did not find the CA)
new_case 3proxy-mbedtls-issuer-der
ok "issuer copied from the CA subject after set_issuer_name" "$(fn_body "$WORK/ssllib-added" ssl_copy_cert | awk '/mbedtls_x509write_crt_set_issuer_name\(&wr, issuer\);/ { s = NR } /issuer_from_ca_mbedtls\(&wr, &config->CA_cert->subject\);/ { c = NR } END { print (s && c == s + 1) }')|$(fn_body "$WORK/ssllib-added" issuer_from_ca_mbedtls | grep -c -e 'n->val.tag = c->val.tag;' -e 'n->next = head;')" "1|2"

# the mbedTLS last error code and its text are per thread (one global was
# written by every connection's thread, so a log line could carry another
# connection's error)
new_case 3proxy-mbedtls-last-error
ok "thread-local error state" "$(grep -c -e '^static __thread int mbedtls_last_err = 0;$' -e '^static __thread char mbedtls_errbuf\[256\];$' "$WORK/ssllib-added")|$(fn_body "$WORK/ssllib-added" getSSLErr | grep -c '[^_]errbuf')" "2|0"
# the peer's close_notify reads as end of data (0), as with OpenSSL; -1
# with errno made 3proxy drop what was still due to that peer (sockmap.c)
new_case 3proxy-mbedtls-close-notify
ok "close_notify read as 0" "$(fn_body "$WORK/ssllib-added" ssl_read | awk '/MBEDTLS_ERR_SSL_PEER_CLOSE_NOTIFY\) return 0;/ { c = NR } /if\(ret < 0\)/ { e = NR } END { print (c && e > c) }')" 1
# parse_ciphers keeps the old block when realloc fails, and frees it
new_case 3proxy-mbedtls-realloc
fn_body "$WORK/ssl_mbedtls.c" parse_ciphers > "$WORK/pciph"
ok "realloc result checked before it replaces ids" "$(grep -c 'ids = (int \*)realloc(ids' "$WORK/pciph")|$(grep -c -e 'more = (int \*)realloc(ids, ' -e '^      ids = more;$' "$WORK/pciph")" "0|2"
# ssl_client_verify with no CA option loads the system bundle (the mbedTLS
# build depends on ca-bundle, which installs it); when it cannot be read the
# setup fails (closed, C1) with a line naming the file
new_case 3proxy-mbedtls-default-ca
ok "default CA file" "$(grep -c '^#define DEFAULT_CLIENT_CA_FILE "/etc/ssl/certs/ca-certificates.crt"$' "$WORK/ssl_mbedtls.c")|$(grep -c 'load_ca(chain, DEFAULT_CLIENT_CA_FILE, NULL, NULL);' "$WORK/cfgctx")" "1|1"
ok "default CA only without a CA option" "$(awk '/!config->client_ca_file && !config->client_ca_dir &&/ { c = NR } /load_ca\(chain, DEFAULT_CLIENT_CA_FILE/ { l = NR } END { print (c && l > c && l - c <= 4) }' "$WORK/cfgctx")" 1
ok "unreadable default CA reported" "$(grep -A3 'load_ca(chain, DEFAULT_CLIENT_CA_FILE' "$WORK/cfgctx" | grep -c 'fprintf(stderr, "ssl_client_verify: no CA option and %s cannot be')" 1
ok "mbedTLS build depends on ca-bundle" "$(grep -c '^	+PACKAGE_3proxy_MBEDTLS:ca-bundle \\$' "$TOP/packages/net/3proxy/Makefile")" 1
# *_ciphersuites and *_cipher_list are merged (ciphersuites first, each
# suite once) on both sides; the cipher_list was dropped when both were set
new_case 3proxy-mbedtls-cipher-merge
ok "both lists passed on both sides" "$(grep -c -e 'parse_ciphers(config->client_ciphersuites,$' -e 'parse_ciphers(config->server_ciphersuites,$' "$WORK/cfgctx")|$(grep -c -e '^ *config->client_cipher_list, &ids);$' -e '^ *config->server_cipher_list, &ids);$' "$WORK/cfgctx")|$(grep -c '? config->[a-z]*_ciphersuites$' "$WORK/cfgctx")" "2|2|0"
ok "joined first, then second" "$(grep -c -e '^  memcpy(copy, first, l1);$' -e "^  copy\[l1\] = ',';$" -e '^  memcpy(copy + l1 + 1, second, l2 + 1);$' "$WORK/pciph")" 3
ok "duplicates dropped" "$(awk '/for \(i = 0; i < n && ids\[i\] != id; i\+\+\)/ { f = NR } /^    if \(i == n\)$/ { c = NR } /^      ids\[n\+\+\] = id;$/ { a = NR } END { print (f && c > f && a == c + 1) }' "$WORK/pciph")" 1
# an unseeded DRBG gives a predictable stream: ssl_init records the seed,
# ssl_filter_open refuses TLS (returns while "failed" is set) without it
new_case 3proxy-mbedtls-rng
ok "seed recorded" "$(awk '/^\+[ \t]*ret = mbedtls_ctr_drbg_seed/ { on = 1 } on && /ssl_rng_seeded = 1;/ { print "set"; exit }' "$TOP/$P3")" set
ok "unseeded refused" "$(awk '/sc->failed = 1;/ { f = NR } /^  if \(!ssl_rng_seeded\) \{$/ && f { r = NR } r && NR <= r + 3 && /^    return sc;$/ { print NR - f; exit }' "$WORK/fopen")" 3

# libopenssl-gost provider patches (not compiled here). 0003 asym cipher
# set_ctx_params: d2i_X509_ALGOR advances the pointer it is given, so it
# parses through a copy and the buffer from OSSL_PARAM_get_octet_string is
# freed through the original pointer.
new_case gost-asym-cipher-aid
PG=packages/libs/libopenssl-gost/patches
patch_added $PG/0003-Add-transport-keys-for-provider.patch gost_prov_asym_cipher.c > "$WORK/asym.c"
fn_body "$WORK/asym.c" gost_asym_cipher_set_ctx_params > "$WORK/setp"
ok "d2i on the allocated pointer" "$(grep -c 'd2i_X509_ALGOR(NULL, [^,]*&aid,' "$WORK/setp")" 0
ok "parsed through a copy, original freed" "$(grep -c -e '^ *der = aid;$' -e 'd2i_X509_ALGOR(NULL, &der,' -e '^ *OPENSSL_free(aid);$' "$WORK/setp")" 3
# dupctx selects the key parts the key has, as init does: a recipient's
# public-only key is copied (asking for the private part makes the copy
# fail).
new_case gost-asym-cipher-dup
fn_body "$WORK/asym.c" gost_asym_cipher_dupctx > "$WORK/asymdup"
ok "keypair selection asked in dupctx" "$(grep -c 'OSSL_KEYMGMT_SELECT_KEYPAIR' "$WORK/asymdup")" 0
ok "private and public part chosen by presence" "$(grep -c -e 'EC_KEY_get0_private_key(src->key_data->ec) != NULL' -e 'EC_KEY_get0_public_key(src->key_data->ec) != NULL' -e 'keymgmt_dup(src->key_data, selection);' "$WORK/asymdup")" 3
# the gettable list names only what get_ctx_params returns
new_case gost-asym-cipher-gettable
fn_body "$WORK/asym.c" gost_asym_cipher_gettable_ctx_params > "$WORK/gettable"
ok "gettable table" "$(grep -c 'return gost_asym_cipher_gettable_params;' "$WORK/gettable")|$(awk '/^static const OSSL_PARAM gost_asym_cipher_gettable_params\[\]/ { on = 1; next } on && /OSSL_PARAM_END/ { exit } on' "$WORK/asym.c" | tr -d ' \n')" "1|OSSL_PARAM_octet_string(OSSL_ASYM_CIPHER_PARAM_KEY_ENC_ALGORITHM_ID,NULL,0),"

# 0004 MAC over the signature API: a duplicated context keeps the saved
# key, which a one-shot sign on the copy re-keys from.
new_case gost-signature-mac-dup
patch_added $PG/0004-Add-keymgmt-for-secret-keys-and-MAC-with-sign-provid.patch gost_prov_signature_mac.c > "$WORK/sigmac.c"
fn_body "$WORK/sigmac.c" sig_mac_dupctx > "$WORK/sigdup"
ok "key copied in dupctx" "$(grep -c 'memcpy(dst->key, src->key, sizeof(dst->key));' "$WORK/sigdup")" 1
# Re-keying a keyed context (one-shot sign, a second sign init) cleans it
# up first: SET_KEY alone runs the OMAC init, which drops the CMAC context
# pointer without freeing it. SET_KEY is sent from sig_mac_rekey only.
new_case gost-signature-mac-rekey
fn_body "$WORK/sigmac.c" sig_mac_rekey > "$WORK/rekey"
ok "rekey: cleanup, init, SET_KEY" "$(grep -o -e 'GOST_digest_ctx_cleanup' -e 'GOST_digest_ctx_init' -e 'EVP_MD_CTRL_SET_KEY' "$WORK/rekey" | tr '\n' ' ')" "GOST_digest_ctx_cleanup GOST_digest_ctx_init EVP_MD_CTRL_SET_KEY "
ok "SET_KEY sent outside sig_mac_rekey" "$(grep -c 'EVP_MD_CTRL_SET_KEY' "$WORK/sigmac.c")" 1
ok "sign init and one-shot sign re-key" "$(fn_body "$WORK/sigmac.c" sig_mac_digest_sign_init | grep -c 'sig_mac_rekey(sigctx)')|$(fn_body "$WORK/sigmac.c" sig_mac_digest_sign | grep -c 'sig_mac_rekey(sigctx)')" "1|1"
# The "tlstree" md-param is an 8-byte sequence number (the TLSTREE ctrl
# reads 8 bytes, gost_tls12_additional_tlstree.c): a NULL or shorter one
# is refused before the ctrl.
new_case gost-signature-mac-tlstree
fn_body "$WORK/sigmac.c" sig_mac_set_ctx_md_params > "$WORK/mdp"
ok "tlstree length checked before the ctrl" "$(awk '/tlstree == NULL \|\| tlstree_len != 8\)/ { c = NR } /EVP_MD_CTRL_TLSTREE/ { t = NR } END { print (c && t > c) }' "$WORK/mdp")" 1

# 0005 TLS MAC cut: a copied cipher context keeps tls-mac-size and gets a
# buffer of its own (gost_prov_cipher.c is patched, not new: the "+" lines
# of its hunks are checked).
new_case gost-cipher-dup-tls-mac
patch_added $PG/0005-Add-OSSL_CIPHER_PARAM_TLS_MAC-handler-for-ciphers.patch gost_prov_cipher.c > "$WORK/cipher-added"
ok "own buffer and size in the copy" "$(grep -c -e 'dst->tls_mac = OPENSSL_malloc(src->tls_mac_size);' -e 'memcpy(dst->tls_mac, src->tls_mac, src->tls_mac_size);' -e 'dst->tls_mac_size = src->tls_mac_size;' "$WORK/cipher-added")|$(grep -c 'dst->tls_mac = src->tls_mac;' "$WORK/cipher-added")" "3|0"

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

# telegrambot keeps the bot token in /etc/config/telegrambot; the package
# installs it 0600.
new_case telegrambot-config-mode
ok "telegrambot config chmod 0600" "$(grep -c '^	chmod 0600 $(1)/etc/config/telegrambot$' "$TOP/packages/net/telegrambot/Makefile")" 1

# ssw init update_cron: the schedule options (uci ssw, writable through the
# luci-app-ssw grant) become crontab fields of root's crontab and shell
# arithmetic; only their shape is accepted.
new_case ssw-cron
{
	sed -n '/^time_to_cron()/,/^}/p; /^time_add_min()/,/^}/p; /^cron_shift_days()/,/^}/p; /^cron_period_fields()/,/^}/p; /^update_cron()/,/^}/p' \
		"$TOP/packages/net/ssw/root/etc/init.d/ssw"
} > "$WORK/sswcron"
ssw_cron() { # TIME_ON DURATION [PERIOD [PERIOD_DAYS WEEKDAY]]
	printf '0 1 * * * existing-job\n' > "$WORK/crontab"
	env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" CRON="$WORK/crontab" T="$1" D="$2" P="${3-}" PD="${4-}" W="${5-}" "$SH" -c '
		CRON_FILE=$CRON; CRON_TAG="# ssw-schedule"
		logger() { echo "logger $*" >> "$STUB_LOG"; }
		config_get() { case "$3" in enable) v=1 ;; time_on) v=$T ;; duration) v=$D ;; period) v=$P ;; period_days) v=$PD ;; weekday) v=$W ;; *) v= ;; esac; eval "$1=\${v:-\$4}"; }
		. "$0"; update_cron' "$WORK/sswcron" > /dev/null 2>&1
}
ssw_cron '0:0 * * * * echo injected > /dev/null #' 0
ok "time_on with cron fields" "$(cat "$WORK/crontab")" "0 1 * * * existing-job"
ssw_cron '07:30' '5+a[$(echo injected > '"$WORK"'/injected)]'
ok "duration as shell code" "$(cat "$WORK/injected" 2> /dev/null)|$(cat "$WORK/crontab")" "|0 1 * * * existing-job"
ssw_cron '07:30' 90
ok "valid schedule" "$(cat "$WORK/crontab")" "0 1 * * * existing-job
30 7 * * * /usr/share/ssw_schedule.sh # ssw-schedule
0 9 * * * /usr/share/ssw_schedule.sh revert # ssw-schedule"
# a revert past midnight runs on the following day: the weekday and the
# day of month move with it (the revert ran on the switch day, almost a
# week or N days later)
ssw_cron '23:30' 60 weekly 1 6
ok "weekly revert past midnight" "$(sed 1d "$WORK/crontab")" "30 23 * * 6 /usr/share/ssw_schedule.sh # ssw-schedule
30 0 * * 0 /usr/share/ssw_schedule.sh revert # ssw-schedule"
# (busybox crond fills "*/3" from day 0: the switch runs on days 3, 6, ...,
# so the reverts run on days 4, 7, ...)
ssw_cron '23:00' 120 interval 3 1
ok "interval revert past midnight" "$(sed -n 3p "$WORK/crontab")" "0 1 4-31/3 * * /usr/share/ssw_schedule.sh revert # ssw-schedule"
ssw_cron '23:30' 60 daily 1 1
ok "daily revert past midnight" "$(sed -n 3p "$WORK/crontab")" "30 0 * * * /usr/share/ssw_schedule.sh revert # ssw-schedule"
: > "$WORK/log"
ssw_cron '12:00' 44640 interval 3 1
ok "revert past day 31: not scheduled" "$(sed 1d "$WORK/crontab" | grep -c revert)|$(grep -c 'past the end of the month' "$WORK/log")" "0|1"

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
# the failover "Auto-revert to default SIM" switch is gone: nothing
# implemented it. The page no longer offers it, and an old config that
# still has option revert is ignored.
echo 'ssw.failover.revert=1' >> "$WORK/uci"
run_extract "$WORK/code" 'get_vars; echo "${revert-unset}"'
ok "old option revert read" "$(cat "$WORK/out")" "unset"
ok "failover options on the page" "$(awk '/s = m.section\(form.TypedSection, .failover.,/ { on = 1 } on && /s = m.section\(form.TypedSection, .schedule.,/ { on = 0 }
	on && match($0, /s\.option\(form\.[A-Za-z]+, '"'"'[a-z_0-9]+'"'"'/) { x = substr($0, RSTART, RLENGTH); sub(/.*, '"'"'/, "", x); sub(/'"'"'$/, "", x); printf "%s ", x }' \
	"$TOP/luci/applications/luci-app-ssw/htdocs/luci-static/resources/view/modem/ssw.js")" "enable apn1 apn2 rsrp interval times_rsrp "

# ssw_schedule.sh get_vars (cron, root): uci values are data, too.
new_case ssw-schedule-get-vars
extract packages/net/ssw/root/usr/share/ssw_schedule.sh '^get_vars[(][)]' '^}' > "$WORK/code"
cat >> "$WORK/uci" << EOF
ssw.modem.gpio=gpio5
ssw.sim.gpio=gpio6;echo injected > $WORK/injected
ssw.sim.value=1
EOF
run_extract "$WORK/code" 'get_vars; echo "$modem_gpio|$sim_gpio|$sim_value"'
ok "options read" "$(cat "$WORK/out")" "gpio5|gpio6;echo injected > $WORK/injected|1"
ok "uci value executed" "$(cat "$WORK/injected" 2> /dev/null)" ""

# ssw_schedule.sh sets the APN of the slot it switches to (the schedule apn
# option, documented in LuCI and ssw_track.sh, was never applied): reserve
# slot ssw.schedule.apn, else failover apn2; default slot failover apn1,
# else the APN from before the switch
new_case ssw-schedule-apn
SS="$WORK/ss"
mkdir -p "$SS/gpio/modem" "$SS/gpio/sim"
sed -e "s#/sys/class/gpio#$SS/gpio#g" -e "s#/var/run/ssw-schedule.apn#$SS/saved#" "$TOP/packages/net/ssw/root/usr/share/ssw_schedule.sh" > "$SS/sched.sh"
printf '%s\n' '#!/bin/sh' 'echo "logger $*" >> "$STUB_LOG"' > "$WORK/bin/logger"
printf '%s\n' '#!/bin/sh' 'echo "ifup $*" >> "$STUB_LOG"' > "$WORK/bin/ifup"
chmod 755 "$WORK/bin/logger" "$WORK/bin/ifup"
mkdir -p "$SS/bin"
p=$(command -v tail) && ln -s "$p" "$SS/bin/tail"
ss_run() {
	env -i PATH="$WORK/bin:$SS/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" "$SS/sched.sh" "$@" > /dev/null 2>&1
	wait
}
printf '%s\n' ssw.modem.gpio=modem ssw.modem.value=0 ssw.sim.gpio=sim ssw.sim.value=1 ssw.schedule.apn=sched.example \
	ssw.failover.apn2=reserve.example "network.wwan.device=/sys/devices/platform/usb" network.wwan.apn=main.example > "$WORK/uci"
echo 1 > "$SS/gpio/sim/value"
ss_run
ok "reserve slot: schedule apn" "$(cat "$SS/gpio/sim/value")|$(grep '^network.wwan.apn=' "$WORK/uci")" "0|network.wwan.apn=sched.example"
ss_run revert
ok "default slot: APN from before the switch" "$(cat "$SS/gpio/sim/value")|$(grep '^network.wwan.apn=' "$WORK/uci")|$([ -f "$SS/saved" ] && echo saved)" "1|network.wwan.apn=main.example|"
printf '%s\n' ssw.modem.gpio=modem ssw.modem.value=0 ssw.sim.gpio=sim ssw.sim.value=1 ssw.failover.apn1=default.example \
	ssw.failover.apn2=reserve.example "network.wwan.device=/sys/devices/platform/usb" > "$WORK/uci"
ss_run
ok "reserve slot: failover apn2" "$(grep '^network.wwan.apn=' "$WORK/uci")" "network.wwan.apn=reserve.example"
ss_run revert
ok "default slot: failover apn1" "$(grep '^network.wwan.apn=' "$WORK/uci")" "network.wwan.apn=default.example"
rm -f "$WORK/bin/logger" "$WORK/bin/ifup"

# LuCI packages with an rpcd ACL file: a package postinst replaces the
# luci.mk one that reloads rpcd, so it must reload rpcd itself, or a new or
# changed ACL is not used until rpcd restarts.
new_case luci-postinst-rpcd
bad=
for d in "$TOP"/luci/*/*/root/usr/share/rpcd/acl.d; do
	m=${d%/root/usr/share/rpcd/acl.d}/Makefile
	grep -q '^define Package/.*/postinst' "$m" && ! grep -q 'rpcd' "$m" && bad="$bad ${m#"$TOP"/}"
done
ok "postinst without rpcd reload" "$bad" ""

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

# msg_control recv/sent: the inbox and outbox lists are JSON built with jq;
# quotes, backslashes and line breaks in a message must give valid JSON
# that holds the text as typed (needs jq; skipped without it).
new_case msg-control-json
JQ=$(command -v jq || true)
if [ -n "$JQ" ]; then
	mkdir -p "$WORK/binm"
	for t in jq find sort basename sed awk cat tr; do
		p=$(command -v "$t") && ln -s "$p" "$WORK/binm/$t"
	done
	printf 'From: 491700000001\nModem: GSM1\nSent: 26-11-14 10:00:00\nReceived: 26-11-14 10:00:05\n\nsay "hi" a\\b [x] Moscow ^\r\n' > "$WORK/spool/sms/incoming/GSM1.in1"
	printf 'To: 491700000002\nModem: GSM1\nSent: 26-11-14 11:00:00\nSending_time: 1\n\nline one "q" a\\b\nline two [x]\n' > "$WORK/spool/sms/sent/GSM1.out1"
	env -i PATH="$WORK/binm" "$SH" "$WORK/msg_control" recv > "$WORK/recv.json" 2> /dev/null
	env -i PATH="$WORK/binm" "$SH" "$WORK/msg_control" sent > "$WORK/sent.json" 2> /dev/null
	ok "inbox message" "$("$JQ" -r '.recv[0].content' "$WORK/recv.json" 2>&1)" 'say "hi" a\b [x] Moscow ^'
	ok "outbox message" "$("$JQ" -r '.sent[0].content' "$WORK/sent.json" 2>&1)" 'line one "q" a\b
line two [x]'
	# header fields come from the header block only: body lines such as
	# "Sent: ..." or "From: ..." must not be taken for them, and a quote in a
	# header value must not break the list
	printf 'To: 4917"02\nModem: GSM1\nSent: 26-11-14 12:00:00\nSending_time: 2\n\nReply To: Bob\nSent: by me\nModem: GSM9\nSending_time: 9\n' > "$WORK/spool/sms/sent/GSM1.out2"
	printf 'From: 491700000003\nModem: GSM1\nSent: 26-11-14 12:00:00\nReceived: 26-11-14 12:00:05\n\nFrom: Alice\nModem: GSM9\nSent: x\nReceived: y\n' > "$WORK/spool/sms/incoming/GSM1.in2"
	# a spool file name is data, too
	printf 'From: 491700000004\nModem: GSM1\n\nhi\n' > "$WORK/spool/sms/incoming/GSM1.q\"1"
	printf 'To: 491700000004\nModem: GSM1\n\nhi\n' > "$WORK/spool/sms/sent/GSM1.q\"1"
	env -i PATH="$WORK/binm" "$SH" "$WORK/msg_control" recv > "$WORK/recv.json" 2> /dev/null
	env -i PATH="$WORK/binm" "$SH" "$WORK/msg_control" sent > "$WORK/sent.json" 2> /dev/null
	ok "file names with a quote" "$("$JQ" -r '[(.recv // .sent)[] | select(.filename == "GSM1.q\"1")] | length' "$WORK/recv.json" "$WORK/sent.json" 2>&1 | tr '\n' ' ')" "1 1 "
	ok "outbox list is valid JSON" "$("$JQ" -e . "$WORK/sent.json" > /dev/null 2>&1 && echo valid)" valid
	ok "outbox header fields" "$("$JQ" -r '.sent[] | select(.filename == "GSM1.out2") | .modem + "|" + .to + "|" + .sent + "|" + .time' "$WORK/sent.json" 2>&1)" 'GSM1|4917"02|26-11-14 12:00:00|2'
	ok "inbox list is valid JSON" "$("$JQ" -e . "$WORK/recv.json" > /dev/null 2>&1 && echo valid)" valid
	ok "inbox message over several lines" "$("$JQ" -r '.recv[] | select(.filename == "GSM1.in2") | .content' "$WORK/recv.json" 2>&1)" 'From: Alice
Modem: GSM9
Sent: x
Received: y'
	ok "inbox header fields" "$("$JQ" -r '.recv[] | select(.filename == "GSM1.in2") | .modem + "|" + .from + "|" + .srecv + "|" + .drecv' "$WORK/recv.json" 2>&1)" 'GSM1|491700000003|26-11-14 12:00:00|26-11-14 12:00:05'
else
	echo "SKIP msg-control-json: no jq"
fi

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

# libopenssl-gost engine and provider install a modules.cnf.d file and
# restart /etc/init.d/openssl; both come only with libopenssl-conf.
new_case gost-openssl-conf-dependency
ok "engine and provider depend on libopenssl-conf" "$(awk '/^define Package\/libopenssl-gost-(engine|provider)$/ { on = 1 } on && /^endef$/ { on = 0 } on && /^  DEPENDS:=.*\+libopenssl-conf/ { n++ } END { print n + 0 }' "$TOP/packages/libs/libopenssl-gost/Makefile")" 2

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
# "-n" and backslashes reach atinout as typed (no echo option or escape
# handling).
for c in '-n' 'AT+X="a\tb\\c"'; do
	: > "$WORK/log.stdin"
	env -i PATH="$WORK/bin2:$WORK/bin" STUB_LOG="$WORK/log" "$SH" \
		"$TOP/luci/applications/luci-app-atinout/root/usr/bin/luci-app-atinout" "$c" /dev/ttyUSB2
	ok "AT command $c sent" "$(cat "$WORK/log.stdin")" "$c"
done
# the port is opened for writing: only modem port names reach atinout
: > "$WORK/log"
for p in /etc/rc.local /dev/ttyUSB /dev/ttyUSB0/../../etc/rc.local /dev/ttyACMx /dev/wwanat0 /dev/wwan0at /dev/wwan0atat1 ../ttyUSB0; do
	env -i PATH="$WORK/bin2:$WORK/bin" STUB_LOG="$WORK/log" "$SH" \
		"$TOP/luci/applications/luci-app-atinout/root/usr/bin/luci-app-atinout" ATI "$p" 2> /dev/null
	echo "rc $?" >> "$WORK/log"
done
ok "other files refused" "$(grep -c '^atinout' "$WORK/log")|$(grep -c '^rc 1$' "$WORK/log")" "0|8"
: > "$WORK/log"
for p in /dev/ttyUSB10 /dev/ttyACM0 /dev/wwan0at1; do
	env -i PATH="$WORK/bin2:$WORK/bin" STUB_LOG="$WORK/log" "$SH" \
		"$TOP/luci/applications/luci-app-atinout/root/usr/bin/luci-app-atinout" ATI "$p"
done
ok "modem ports accepted" "$(grep '^atinout' "$WORK/log" | tr '\n' '|')" "atinout - /dev/ttyUSB10 -|atinout - /dev/ttyACM0 -|atinout - /dev/wwan0at1 -|"
# rpcd kills the helper pid with SIGKILL when its exec timeout expires
# (rpcd file.c rpc_file_exec_timeout_cb): atinout must be that pid and die
# with it, not a pipeline child left holding the port.
new_case atinout-helper-killed
REAL_SLEEP=$(command -v sleep)
mkdir -p "$WORK/binh"
ln -s "$(command -v cat)" "$WORK/binh/cat"
printf '#!/bin/sh\necho "$$" > "$STUB_LOG.pid"\ncat > "$STUB_LOG.hang"\nexec %s 30\n' "$REAL_SLEEP" > "$WORK/binh/atinout"
chmod 755 "$WORK/binh/atinout"
env -i PATH="$WORK/binh" STUB_LOG="$WORK/log" "$SH" \
	"$TOP/luci/applications/luci-app-atinout/root/usr/bin/luci-app-atinout" 'AT+COPS=?' /dev/ttyUSB2 > /dev/null 2>&1 &
hpid=$!
n=0
while [ ! -s "$WORK/log.pid" ] || [ ! -s "$WORK/log.hang" ]; do
	n=$((n + 1)); [ "$n" -gt 100 ] && break
	"$REAL_SLEEP" 0.1
done
apid=$(cat "$WORK/log.pid" 2> /dev/null)
kill -9 "$hpid" 2> /dev/null
wait "$hpid" 2> /dev/null
"$REAL_SLEEP" 0.2
alive=
[ -n "$apid" ] && kill -0 "$apid" 2> /dev/null && alive=yes
ok "atinout left running after rpcd's SIGKILL" "$alive" ""
[ -n "$apid" ] && kill -9 "$apid" 2> /dev/null
ok "hanging call got the command" "$(cat "$WORK/log.hang" 2> /dev/null)" "AT+COPS=?"


# dnsd init.d: the proxy URL (it may hold user:password) is not on the
# daemon command line, which every local user can read in /proc; libcurl
# takes it from all_proxy in the instance environment instead. procd_*,
# config_* and uci_validate_section are stand-ins.
dnsd_start() {
	: > "$WORK/log"; : > "$WORK/dncmd"
	(cd "$WORK/dncwd" && env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" CMDF="$WORK/dncmd" "$SH" -c '
		config_load() { :; }
		config_foreach() { "$1" main; }
		uci_validate_section() {
			local sec=$3 spec n d
			shift 3
			for spec in "$@"; do
				n=${spec%%:*}; d=${spec##*:}
				case "$spec" in *:*:*) ;; *) d= ;; esac
				eval "$n=\$(uci -q get dnsd.$sec.$n)"
				[ -n "$(eval echo \"\$$n\")" ] || eval "$n=\$d"
			done
		}
		logger() { echo "logger $*" >> "$STUB_LOG"; }
		procd_open_instance() { :; }
		procd_close_instance() { :; }
		procd_set_param() {
			case "$1" in
			command) shift; printf "%s\n" "$@" > "$CMDF" ;;
			env) shift; echo "env $*" >> "$STUB_LOG" ;;
			esac
		}
		procd_append_param() { [ "$1" = command ] && { shift; printf "%s\n" "$@" >> "$CMDF"; }; :; }
		. "$0"; start_service' "$TOP/packages/net/dnsd/files/dnsd.init" > /dev/null 2>&1)
}
# deepbot keeps the Telegram bot token and the DeepSeek API key in
# /etc/config/deepbot; the package installs it 0600 (INSTALL_CONF).
new_case deepbot-config-mode
ok "deepbot config installed with INSTALL_CONF" "$(grep -c '^	$(INSTALL_CONF) ./files/etc/config/deepbot \\$' "$TOP/packages/net/deepbot/Makefile")" 1

new_case dnsd-init
mkdir -p "$WORK/dncwd"
: > "$WORK/dncwd/example-file"
cat >> "$WORK/uci" << 'END'
dnsd.main.enabled=1
dnsd.main.url=https://doh.example.com/dns-query
dnsd.main.bootstrap=192.0.2.53 [2001:db8::53]:53
dnsd.main.proxy=socks5h://user:example-secret@192.0.2.10:1080
END
dnsd_start
ok "proxy credentials on the command line" "$(grep -c example-secret "$WORK/dncmd")" 0
ok "proxy in the instance environment" "$(grep '^env ' "$WORK/log")" "env all_proxy=socks5h://user:example-secret@192.0.2.10:1080"
ok "daemon arguments" "$(tr '\n' ' ' < "$WORK/dncmd")" \
	"/usr/sbin/dnsd --url https://doh.example.com/dns-query --listen 127.0.0.1 --port 5053 --bootstrap 192.0.2.53,[2001:db8::53]:53 --foreground "
sed -i '/^dnsd.main.proxy=/d' "$WORK/uci"
dnsd_start
ok "no proxy: no environment" "$(grep -c '^env ' "$WORK/log")" 0
# bootstrap list values are data: "*" is not expanded against the cwd
echo "dnsd.main.bootstrap=192.0.2.53 *" >> "$WORK/uci"
sed -i '/^dnsd.main.bootstrap=192.0.2.53 \[/d' "$WORK/uci"
dnsd_start
ok "bootstrap with a glob character" "$(grep -A1 -x -e '--bootstrap' "$WORK/dncmd" | sed -n 2p)" "192.0.2.53,*"


# microdns shipped defaults: off (port 53 is dnsmasq's on OpenWrt), and the
# upstream servers from netifd's resolv.conf.auto (/etc/resolv.conf lists
# dnsmasq itself). The init script falls back to the same values when an
# option is missing. config_* and procd_* are stand-ins reading the uci stub.
microdns_start() {
	: > "$WORK/mdcmd"
	env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" CMDF="$WORK/mdcmd" "$SH" -c '
		config_load() { :; }
		config_get() { local v; v=$(uci -q get "microdns.$2.$3") || v=$4; eval "$1=\$v"; }
		config_get_bool() { config_get "$@"; case "$(eval echo \"\$$1\")" in 1|on|true|yes|enabled) eval "$1=1" ;; *) eval "$1=0" ;; esac; }
		procd_open_instance() { echo started >> "$CMDF"; }
		procd_close_instance() { :; }
		procd_set_param() { [ "$1" = command ] && { shift; printf "%s\n" "$@" >> "$CMDF"; }; :; }
		procd_append_param() { [ "$1" = command ] && { shift; printf "%s\n" "$@" >> "$CMDF"; }; :; }
		. "$0"; start_service' "$TOP/packages/net/microdns/files/microdns.init" > /dev/null 2>&1
}
# luci-app-rtorrent shipped an XML-RPC CGI whose Basic-auth password was
# fixed in the public source; the CGI and its rpc() handler are removed.
new_case rtorrent-no-cgi
RTL=luci/applications/luci-app-rtorrent
ok "CGI and fixed credential" "$(ls "$TOP/$RTL/htdocs/cgi-bin" 2> /dev/null | grep -c .)|$(grep -c -e 'HTTP_AUTH' -e '^function rpc(' "$TOP/$RTL/root/usr/lib/lua/rtorrent.lua")" "0|0"

new_case microdns-defaults
MDC=$TOP/packages/net/microdns/files/microdns.config
ok "shipped enabled and resolv" "$(sed -n "s/^[[:space:]]*option enabled '\\(.*\\)'$/\\1/p" "$MDC")|$(sed -n "s/^[[:space:]]*option resolv '\\(.*\\)'$/\\1/p" "$MDC")" "0|/tmp/resolv.conf.d/resolv.conf.auto"
ok "shipped port and address" "$(sed -n "s/^[[:space:]]*option port '\\(.*\\)'$/\\1/p" "$MDC")|$(sed -n "s/^[[:space:]]*option address '\\(.*\\)'$/\\1/p" "$MDC")" "53|::"
microdns_start
ok "no options: not started" "$(cat "$WORK/mdcmd")" ""
echo "microdns.main.enabled=1" >> "$WORK/uci"
microdns_start
ok "enabled, no resolv option: resolv fallback" "$(tr '\n' ' ' < "$WORK/mdcmd")" "started /usr/bin/microdns -r /tmp/resolv.conf.d/resolv.conf.auto "
# luci-app-rtorrent pages are Lua CBI forms (form()/cbi() load luci.cbi,
# which only luci-compat ships; luci.mk adds only luci-lua-runtime).
new_case rtorrent-luci-compat
ok "luci-compat dependency" "$(grep -c '^LUCI_DEPENDS.*+luci-compat' "$TOP/luci/applications/luci-app-rtorrent/Makefile")" 1

# microdns (source shape check, the C code is not compiled here): a thread
# runs on musl's default 128 KiB stack (musl src/internal/pthread_impl.h
# DEFAULT_STACK_SIZE), so a pthread start routine (static void *f(void *))
# must not keep two DNS_MAX (64 KiB) arrays in automatic storage.
new_case microdns-thread-stack
ok "pthread routines with two or more automatic DNS_MAX arrays" "$(awk '
	/^static void \*$/ { want = 1; next }
	want && /^[a-z_]+\(void \*[a-z]*\)$/ { fn = $0; sub(/\(.*/, "", fn); infn = 1; n = 0; want = 0; next }
	{ want = 0 }
	infn && /^    [a-z].*\[DNS_MAX\];/ && !/static/ { n++ }
	infn && /^}/ { if (n >= 2) printf "%s ", fn; infn = 0 }
' "$TOP/packages/net/microdns/src/microdns.c")" ""

# microdns worker cap (source shape check): at most MAX_WORKERS (64) threads
# at a time, of which TCP clients hold at most MAX_TCP_WORKERS (16), so UDP
# queries keep slots. The main loop takes a slot before each pthread_create and
# gives it back when the thread is not started; every return of a worker
# gives it back; a dropped UDP query is still read (recvfrom runs before
# the slot check) and a dropped TCP client is closed.
new_case microdns-worker-cap
MDNS=$TOP/packages/net/microdns/src/microdns.c
ok "cap" "$(sed -n 's/^#define MAX_WORKERS *//p' "$MDNS")|$(sed -n 's/^#define MAX_TCP_WORKERS *//p' "$MDNS")|$(grep -c 'ok = workers < MAX_WORKERS && (!tcp || tcp_workers < MAX_TCP_WORKERS);' "$MDNS")" "64|16|1"
ok "TCP count taken and given back with the slot" "$(fn_body "$MDNS" worker_get | grep -c '^            tcp_workers++;$')|$(fn_body "$MDNS" worker_put | grep -c '^        tcp_workers--;$')" "1|1"
ok "worker returns without worker_put" "$(awk '
	/^(udp|tcp)_worker\(void \*arg\)$/ { fn = $0; sub(/\(.*/, "", fn); next }
	fn && /^}/ { fn = "" }
	fn && /return NULL;/ && prev !~ ("^ *worker_put\\(" (fn == "tcp_worker") "\\);$") { printf "%s:%d ", fn, NR }
	fn && NF { prev = $0 }
' "$MDNS")" ""
ok "tcp_worker frees both buffers on both exits" "$(awk '
	/^tcp_worker\(void \*arg\)$/ { on = 1 }
	on && /^}/ { on = 0 }
	on && /^ *free\(query\);$/ { q++ }
	on && /^ *free\(answer\);$/ { a++ }
	END { print q + 0 "|" a + 0 }
' "$MDNS")" "2|2"
ok "main: slot taken, worker started, slot given back on failure" "$(awk '
	/^main\(/ { on = 1 }
	on && /worker_get\([01]\)/ { g = $0; sub(/.*worker_get\(/, "", g); printf "get%s ", substr(g, 1, 1) }
	on && /pthread_create\(/ { printf "create " }
	on && /worker_put\([01]\);/ { g = $0; sub(/.*worker_put\(/, "", g); printf "put%s ", substr(g, 1, 1) }
' "$MDNS")" "get0 create put0 get1 put1 create put1 "
ok "main: query read before the slot check, TCP client closed when dropped" "$(awk '
	/^main\(/ { on = 1 }
	on && /recvfrom\(/ { r = NR }
	on && /if \(n >= 12 && worker_get\(0\)\) \{/ && r { printf "udp " }
	on && /if \(!worker_get\(1\)\) \{/ { t = NR }
	on && t && NR == t + 1 && /^ *close\(client\);$/ { printf "tcp" }
' "$MDNS")" "udp tcp"


# luci-app-rtorrent: the Lua form pages act on a POST (add torrents, change
# settings) without checking the ACL level, so the ACL grants nothing for
# read; a login with read access only gets 403 (dispatcher.uc
# check_acl_depends returns null).
new_case rtorrent-acl-no-read
ok "ACL read section" "$(grep -c '"read": *{' "$TOP/luci/applications/luci-app-rtorrent/root/usr/share/rpcd/acl.d/luci-app-rtorrent.json")" 0

# telegrambot plugins: parameters typed in the chat are data; a "*" is not
# expanded against the working directory (stub opkg, uci and ping log their
# arguments; the test passes the words with pathname expansion off).
new_case telegrambot-plugin-params
TGP=$TOP/packages/net/telegrambot/root/usr/lib/telegrambot/plugins
mkdir -p "$WORK/bintp" "$WORK/tpcwd"
: > "$WORK/tpcwd/example-file"
for c in opkg uci ping ifconfig; do
	printf '#!/bin/sh\necho "%s $*" >> "$STUB_LOG"\n' "$c" > "$WORK/bintp/$c"
	chmod 755 "$WORK/bintp/$c"
done
for c in "opkg.sh list kmod-*" "opkg.sh install *" "uci.sh show *" "ping.sh *" "functions/ping.sh *" "ifconfig.sh *"; do
	(set -f; cd "$WORK/tpcwd" && env -i PATH="$WORK/bintp:$WORK/bin" STUB_LOG="$WORK/log" "$SH" "$TGP/${c%% *}" ${c#* } > /dev/null 2>&1)
done
ok "plugin parameters with a glob character" "$(grep -c 'example-file' "$WORK/log")|$(tr '\n' '|' < "$WORK/log")" \
	"0|opkg list kmod-*|opkg install *|uci show *|ping * -w 1 -q|ping * -w 1 -q|ifconfig *|"

# telegrambot /opkg on OpenWrt 25.12 and newer: no opkg, apk manages the
# packages (opkg-to-apk cheat sheet); the commands map to apk, run-upgrade
# is refused (the wiki: apk upgrade breaks the system). Stub apk logs argv.
new_case telegrambot-opkg-apk
mkdir -p "$WORK/binapk"
printf '#!/bin/sh\necho "apk $*" >> "$STUB_LOG"\n[ "$1" = info ] && printf "base-files\\nbusybox\\n"\n:\n' > "$WORK/binapk/apk"
chmod 755 "$WORK/binapk/apk"
opkg_apk() { env -i PATH="$WORK/binapk:$WORK/bin" STUB_LOG="$WORK/log" "$SH" "$TGP/opkg.sh" "$@"; }
for c in "update" "list kmod-*" "list-upgrade" "install a b" "remove a" "list-installed"; do (set -f; opkg_apk $c > /dev/null 2>&1); done
ok "apk calls" "$(tr '\n' '|' < "$WORK/log")" "apk update|apk list kmod-*|apk list --upgradeable|apk add a b|apk del a|apk info|"
ok "installed packages" "$(opkg_apk list-installed)" "Installed package(s):
\`\`\`
base-files busybox\`\`\`"
: > "$WORK/log"
ok "run-upgrade refused" "$(opkg_apk run-upgrade)|$(cat "$WORK/log")" "Not run: apk upgrade is unsafe on OpenWrt. Use LuCI Attended Sysupgrade or owut.|"
ok "help names apk" "$(opkg_apk help | grep -c 'commands (apk)')" 1
# install and remove report a failure of the package manager (they said
# "installed"/"removed" whatever apk or opkg returned)
mkdir -p "$WORK/binopkg"
printf '#!/bin/sh\ncase " $* " in *" missing "*) exit 255 ;; esac\n:\n' > "$WORK/binopkg/opkg"
printf '#!/bin/sh\ncase " $* " in *" missing "*) exit 1 ;; esac\n:\n' > "$WORK/binopkg/apk"
chmod 755 "$WORK/binopkg/opkg" "$WORK/binopkg/apk"
mkdir -p "$WORK/binopkga"
cp "$WORK/binopkg/apk" "$WORK/binopkga/apk"
opkg_pm() { d=$1; shift; env -i PATH="$WORK/$d:$WORK/bin" "$SH" "$TGP/opkg.sh" "$@"; }
ok "apk add failure" "$(opkg_pm binopkga install missing)" "Package(s): missing     not installed (apk exit code 1)."
ok "apk del failure" "$(opkg_pm binopkga remove missing)" "Package(s): missing     not removed (apk exit code 1)."
ok "apk del" "$(opkg_pm binopkga remove a)" "Package(s): a     removed."
ok "opkg install failure" "$(opkg_pm binopkg install missing)" "Package(s): missing     not installed (opkg exit code 255)."
ok "opkg remove failure" "$(opkg_pm binopkg remove missing)" "Package(s): missing     not removed (opkg exit code 255)."
ok "opkg install" "$(opkg_pm binopkg install a)" "Package(s): a     installed."
# list of a package opkg does not know names the package (the text left
# the name out: "Package  not found.")
ok "opkg list missing" "$(opkg_pm binopkg list missing)" "Package missing not found."
# list-installed NAME lists only the matching packages, as its help says
ok "list-installed with a name" "$(opkg_apk list-installed busybox)" "Installed package(s):
\`\`\`
busybox\`\`\`"
ok "list-installed with a pattern" "$(opkg_apk list-installed 'base-*')" "Installed package(s):
\`\`\`
base-files\`\`\`"

# telegrambot /uci: show and get print passwords, keys and tokens as ***
# (the bot sent them into the chat: Wi-Fi keys, WireGuard private keys, the
# bot token, the SIM PIN of a modem interface, proxy credentials); other
# values print as they are. The uci stub reads uci show output lines.
new_case telegrambot-uci-mask
cat > "$WORK/uci" << 'END'
wireless.default_radio0=wifi-iface
wireless.default_radio0.ssid='Example Net'
wireless.default_radio0.key='example-wifi-key'
wireless.default_radio0.sae_password='example-sae'
wireless.wep0.key1='example-wep'
network.wg0.private_key='example-private-key'
network.wg0_peer.preshared_key='example-psk'
network.wwan.proto='qmi'
network.wwan.pincode='1234'
network.wwan.auth='chap'
telegrambot.config.bot_token='123456:example-token'
deepbot.main.token_limit='100000'
deepbot.main.proxy='http://user:example-pass@192.0.2.6:3128'
vless-core.main.uri='vless://00000000-0000-4000-8000-000000000001@203.0.113.9:443'
teleproxy.default.socks_auth='exampleuser:example-pass'
dnsd.main.proxy='socks5h://us/er:p@ss@192.0.2.6:1080'
dnsd.second.proxy='user:example-pw@192.0.2.6:8080'
dnsd.third.url='https://doh.example.com/dns-query'
network.t2s.ssh_passphrase='example-phrase'
END
uci_plugin() { env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" "$TOP/packages/net/telegrambot/root/usr/lib/telegrambot/plugins/uci.sh" "$@"; }
for c in wireless network telegrambot deepbot vless-core teleproxy dnsd; do uci_plugin show $c; echo; done > "$WORK/out"
ok "show: secrets printed" "$(grep -c -e example-wifi -e example-sae -e example-wep -e example-private -e example-psk -e 1234 -e example-token -e example-pass -e 00000000-0000 -e 'us/er' -e 'ss@' -e example-pw -e example-phrase "$WORK/out")" 0
# (each show answer is one ``` block: its first and last lines carry the fence)
ok "show: masked lines" "$(grep -c "='\*\*\*'" "$WORK/out")" 10
ok "show: other values" "$(grep -c -e "wireless.default_radio0=wifi-iface$" -e "ssid='Example Net'$" -e "proto='qmi'$" -e "auth='chap'" -e "token_limit='100000'" -e "proxy='http://\*\*\*@192.0.2.6:3128'" \
	-e "proxy='socks5h://\*\*\*@192.0.2.6:1080'" -e "proxy='\*\*\*@192.0.2.6:8080'" -e "url='https://doh.example.com/dns-query'" "$WORK/out")" 9
ok "get: secrets" "$(for n in wireless.default_radio0.key network.wwan.pincode telegrambot.config.bot_token vless-core.main.uri; do uci_plugin get $n; echo; done | tr '\n' '|')" " \`\`\`***\`\`\` :| \`\`\`***\`\`\` :| \`\`\`***\`\`\` :| \`\`\`***\`\`\` :|"
# (the stub's get prints the quotes of its show lines)
ok "get: other values" "$(uci_plugin get wireless.default_radio0.ssid; echo; uci_plugin get deepbot.main.proxy)" " \`\`\`'Example Net'\`\`\` :
 \`\`\`'http://***@192.0.2.6:3128'\`\`\` :"

# luci-app-rtorrent ACL (write section only): the pages read uci rtorrent
# through the login session, so the write section grants the uci "read"
# function too (rpcd session.c, table notation).
new_case rtorrent-acl-uci-read
ok "write section grants uci read and write" "$(grep -c '^				"rtorrent": \[ "read", "write" \]$' "$TOP/luci/applications/luci-app-rtorrent/root/usr/share/rpcd/acl.d/luci-app-rtorrent.json")" 1

# telegrambot wll_list.sh: the DHCP host name in /tmp/dhcp.leases is chosen
# by the LAN client; it must not run as shell code in awk system() nor act
# as a printf format. iw is a stub, /tmp relocated.
new_case telegrambot-wll-list
mkdir -p "$WORK/binw2" "$WORK/tmpw"
printf '#!/bin/sh\n[ "$2" = wlan0 ] && printf "Station 02:00:00:00:00:01 (on wlan0)\\nStation 02:00:00:00:00:02 (on wlan0)\\n"\n:\n' > "$WORK/binw2/iw"
# stub ping: 192.0.2.21 answers, every other address does not
printf '#!/bin/sh\necho "ping $*" >> "$STUB_LOG"\n[ "$1" = 192.0.2.21 ]\n' > "$WORK/binw2/ping"
chmod 755 "$WORK/binw2/iw" "$WORK/binw2/ping"
ln -s "$SH" "$WORK/binw2/sh"
ln -s "$(command -v dirname)" "$WORK/binw2/dirname"
# 02:..:02 has no lease: its line comes from the ARP table
printf 'IP address HW type Flags HW address Mask Device\n192.0.2.22 0x1 0x2 02:00:00:00:00:02 * br-lan\n' > "$WORK/tmpw/arp"
mkdir -p "$WORK/functions"
cp "$TOP/packages/net/telegrambot/root/usr/lib/telegrambot/plugins/functions/ping.sh" "$WORK/functions/ping.sh"
sed -e "s#/tmp/#$WORK/tmpw/#g" -e "s#/proc/net/arp#$WORK/tmpw/arp#g" \
	"$TOP/packages/net/telegrambot/root/usr/lib/telegrambot/plugins/wll_list.sh" > "$WORK/wll.sh"
wll() { # HOSTNAME
	printf '%s\n' "1700000000 02:00:00:00:00:01 192.0.2.21 $1 *" > "$WORK/tmpw/dhcp.leases"
	: > "$WORK/log"
	(cd "$WORK/tmpw" && env -i PATH="$WORK/binw2:$WORK/bin" STUB_LOG="$WORK/log" "$SH" "$WORK/wll.sh" > "$WORK/out" 2> /dev/null)
}
# the targets are relative (the cwd is $WORK/tmpw): the plugin rewrites "_"
# in the lease line, so the name must not depend on the scratch path
wll "x;:>injected"
ok "lease host name run as shell code" "$(cat "$WORK/tmpw/injected" 2> /dev/null && echo injected)" ""
ok "lease host name shown" "$(grep -c '^Device: x;:>injected$' "$WORK/out")" 1
wll "x';:>injected;'"
ok "lease host name with quotes run as shell code" "$(cat "$WORK/tmpw/injected" 2> /dev/null && echo injected)" ""
wll "ex%s%dample"
ok "lease host name as a printf format" "$(grep -c '^Device: ex%s%dample$' "$WORK/out")" 1
# State is a local ping of the IP through functions/ping.sh: of the lease
# (Up) and of the ARP entry (Down)
ok "State of the leased client" "$(grep -A3 '^Device: ex%s%dample$' "$WORK/out" | grep '^State: ')" "State: Up"
ok "State of the ARP-only client" "$(grep -A2 '^IP: 192.0.2.22$' "$WORK/out" | grep '^State: ')" "State: Down"
ok "ping calls" "$(tr '\n' '|' < "$WORK/log")" "ping 192.0.2.21 -w 1 -q|ping 192.0.2.22 -w 1 -q|"
# The list makes no outbound request: no vendor lookup runs, also when the
# cwd holds a functions/get_mac.sh (a stand-in that logs its call) and curl
# is on the PATH; the output is the list as before, line for line.
mkdir -p "$WORK/tmpw/functions"
printf '#!/bin/sh\necho "get_mac $*" >> "$STUB_LOG"\necho "Organization: Example"\n' > "$WORK/tmpw/functions/get_mac.sh"
printf '#!/bin/sh\necho "curl $*" >> "$STUB_LOG"\n' > "$WORK/binw2/curl"
chmod 755 "$WORK/tmpw/functions/get_mac.sh" "$WORK/binw2/curl"
wll example-host
ok "vendor lookup or curl call" "$(grep -c -e '^get_mac' -e '^curl' "$WORK/log")" 0
ok "list output" "$(tr '\n' '|' < "$WORK/out")" \
	"-----------------*wlan0 - 2.4 Ghz*-----------------------|Device: example-host|IP: 192.0.2.21|Mac: 02:00:00:00:00:01|State: Up||IP: 192.0.2.22|Mac: 02:00:00:00:00:02|State: Down||-----------------*wlan1 - 5 Ghz*-------------------------|"

# luci-sms writes /tmp/smsd.conf, which holds the SIM PIN; smsd runs as root
# (smstools3.init starts it without a user), so the file is root-only, also
# when an older 0644 file is already there.
new_case smsd-conf-mode
mkdir -p "$WORK/smsdtmp" "$WORK/smsdetc"
printf 'old\n' > "$WORK/smsdtmp/smsd.conf"
chmod 644 "$WORK/smsdtmp/smsd.conf"
{
	extract luci/applications/luci-app-smstools3/root/etc/init.d/luci-sms '^start_service' '^}' |
		sed -e "s#/usr/share/luci-app-smstools3/event.sh#echo pin = 1234#" -e "s#/tmp/#$WORK/smsdtmp/#g" \
			-e "s#/etc/smsd.conf#$WORK/smsdetc/smsd.conf#" -e "s#ln -s \\([^ ]*\\) /etc#ln -s \\1 $WORK/smsdetc#" \
			-e "s#/etc/init.d/[a-z0-9]*#:#g" -e 's#&$##'
	echo start_service
} > "$WORK/code"
env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" "$SH" "$WORK/code" > /dev/null 2>&1
ok "smsd.conf mode and content" "$(ls -l "$WORK/smsdtmp/smsd.conf" | sed "s/ .*//")|$(cat "$WORK/smsdtmp/smsd.conf")" "-rw-------|pin = 1234"

# luci-app-smstools3 smscommand.sh: a command section with an empty command
# must not fire on every SMS, the sender must equal a root phone number as a
# string (numerically 0100200300 equals 100200300), and the SMS text must
# equal the command.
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
ok "command SMS from root phone" "$(sms_event 100200300 'status')" "ran-status"
ok "command SMS from 0100200300" "$(sms_event 0100200300 'status')" ""
# The trimmed body must equal the command (case-sensitive), not contain it.
ok "command inside other text" "$(sms_event 100200300 'status please')" ""
ok "command with CR/LF and spaces" "$(sms_event 100200300 "$(printf '  status \r\n')")" "ran-status"
ok "command in other case" "$(sms_event 100200300 'Status')" ""
# An optional secret word of the root phone section: the SMS must then be
# "<secret> <command>"; the command alone or a wrong secret runs nothing.
echo 'smstools3.@root_phone[0].secret=w0rd' >> "$WORK/uci"
ok "secret set: command alone" "$(sms_event 100200300 'status')" ""
ok "secret set: secret and command" "$(sms_event 100200300 'w0rd status')" "ran-status"
ok "secret set: wrong secret" "$(sms_event 100200300 'word status')" ""
ok "secret set: secret alone" "$(sms_event 100200300 'w0rd')" ""
ok "secret set: secret glued to the command" "$(sms_event 100200300 'w0rdstatus')" ""
ok "secret set: other sender" "$(sms_event 100200301 'w0rd status')" ""
# Sender and modem come from the header only; body lines "From:"/"Modem:"
# were joined to them (printf also took the value as a format)
sed -n '/^if \[ "$1" == "RECEIVED" \]; then$/,/^    message_modem=/p' \
	"$TOP/luci/applications/luci-app-smstools3/root/usr/share/luci-app-smstools3/smscommand.sh" | sed 1d > "$WORK/smsparse.sh"
printf 'From: 1002%%d\nModem: GSM1\n\nFrom: 00300\nModem: GSM2\n' > "$WORK/sms"
ok "header From:/Modem: only" "$(env -i PATH="$WORK/bin" "$SH" -c '. "$0"; echo "$from|$message_modem"' "$WORK/smsparse.sh" RECEIVED "$WORK/sms")" "1002%d|GSM1"

# teleproxy-config-refresh.sh: HTTP errors must not replace configs, SOCKS
# credentials must not be on the curl command line, no temp files remain.
# The stub curl serves "new <name>", or with CURL_MODE=http404 fails with
# exit 22 under -f and otherwise writes an error page (as curl does).
teleproxy_refresh() { # CURL_MODE
	sed -e "s#/tmp/#$WORK/tmp/#g" -e "s#/etc/teleproxy#$WORK/etc/teleproxy#g" \
		"$TOP/packages/net/teleproxy/files/teleproxy-config-refresh.sh" > "$WORK/refresh.sh"
	env -i PATH="$WORK/bin2:$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" CURL_MODE="$1" \
		"$SH" "$WORK/refresh.sh" > /dev/null 2>&1
}
new_case teleproxy-refresh
mkdir -p "$WORK/bin2"
cat > "$WORK/bin2/curl" << 'END'
#!/bin/sh
echo "curl $*" >> "$STUB_LOG"
out= f= url=
while [ $# -gt 0 ]; do
	case "$1" in
	-o) out=$2; shift ;;
	-K) cat "$2" >> "$STUB_LOG.curlrc"; shift ;;
	-f|--fail) f=1 ;;
	-*) case "$1" in --max-time|--connect-timeout|-x|-m) shift ;; esac ;;
	*) url=$1 ;;
	esac
	shift
done
if [ "$CURL_MODE" = http404 ]; then
	[ -n "$f" ] && exit 22
	echo "404 Not Found" > "$out"
	exit 0
fi
echo "new ${url##*/}" > "$out"
END
chmod 755 "$WORK/bin2/curl"
mkdir -p "$WORK/etc/teleproxy" "$WORK/tmp"
for f in cidr.txt proxy-multi.conf aes-secret; do echo "old $f" > "$WORK/etc/teleproxy/$f"; done
cat >> "$WORK/uci" << 'END'
teleproxy.default.socks=192.0.2.10:1080
teleproxy.default.socks_auth=exampleuser:example-pass
END
teleproxy_refresh http404
ok "configs kept after HTTP error" "$(cat "$WORK/etc/teleproxy/cidr.txt" "$WORK/etc/teleproxy/proxy-multi.conf" "$WORK/etc/teleproxy/aes-secret")" \
	"old cidr.txt
old proxy-multi.conf
old aes-secret"
ok "credentials on curl command line" "$(grep -c 'example-pass' "$WORK/log")" 0
chmod 640 "$WORK/etc/teleproxy/proxy-multi.conf"
chmod 644 "$WORK/etc/teleproxy/aes-secret"
rm "$WORK/etc/teleproxy/cidr.txt"
teleproxy_refresh ok
ok "configs updated" "$(cat "$WORK/etc/teleproxy/cidr.txt" "$WORK/etc/teleproxy/proxy-multi.conf" "$WORK/etc/teleproxy/aes-secret")" \
	"new cidr.txt
new getProxyConfig
new getProxySecret"
ok "proxy credentials passed to curl" \
	"$(grep -q '^proxy-user = "exampleuser:example-pass"$' "$WORK/log.curlrc" 2> /dev/null && echo config)" config
ok "mode of an existing file kept" "$(ls -l "$WORK/etc/teleproxy/proxy-multi.conf" | cut -c1-10)" "-rw-r-----"
# auth_socks, the other name the init reads, also reaches curl
sed -i.bak 's/^teleproxy.default.socks_auth=/teleproxy.default.auth_socks=/' "$WORK/uci"
rm -f "$WORK/log.curlrc"
teleproxy_refresh ok
ok "auth_socks credentials passed to curl" \
	"$(grep -q '^proxy-user = "exampleuser:example-pass"$' "$WORK/log.curlrc" 2> /dev/null && echo config)" config
sed -i.bak 's/^teleproxy.default.auth_socks=/teleproxy.default.socks_auth=/' "$WORK/uci"
ok "mode of a new file" "$(ls -l "$WORK/etc/teleproxy/cidr.txt" | cut -c1-10)" "-rw-r--r--"
# teleproxy reads the --aes-pwd file once, as root, before dropping to
# -u daemon (upstream src/engine/engine.c:227 before :233), so 0600.
ok "mode of an updated aes-secret" "$(ls -l "$WORK/etc/teleproxy/aes-secret" | cut -c1-10)" "-rw-------"
rm "$WORK/etc/teleproxy/aes-secret"
teleproxy_refresh ok
ok "mode of a new aes-secret" "$(ls -l "$WORK/etc/teleproxy/aes-secret" | cut -c1-10)" "-rw-------"
ok "files in /etc/teleproxy" "$(ls -A "$WORK/etc/teleproxy" | tr '\n' ' ')" "aes-secret cidr.txt proxy-multi.conf "
ok "files in /tmp" "$(ls -A "$WORK/tmp")" ""

# telegrambot daemon: a copy without the PATH reset, /tmp relocated and the
# background poll loop run once in the foreground. The Bot API is a stub
# curl that logs its arguments and a config read from stdin (-K -);
# jsonfilter answers one update from chat TG_FROM with text TG_TEXT.
mkdir -p "$WORK/bin3" "$WORK/tmp" "$WORK/plugins"
cat > "$WORK/bin3/curl" << 'END'
#!/bin/sh
echo "curl $*" >> "$STUB_LOG"
k=
for a in "$@"; do
	[ "$k" = 1 ] && [ "$a" = - ] && sed 's/^/curl-config /' >> "$STUB_LOG"
	k=
	[ "$a" = -K ] && k=1
done
echo '{"ok":true}'
END
cat > "$WORK/bin3/jsonfilter" << 'END'
#!/bin/sh
e=
while [ $# -gt 0 ]; do [ "$1" = -e ] && e=$2; shift; done
case "$e" in
'$.ok') [ -f "$STUB_LOG.nook" ] || echo true ;;
'$.result[*].update_id') echo 5 ;;
*message.chat.id) echo "$TG_FROM" ;;
*message.message_id) echo 7 ;;
*message.text) echo "$TG_TEXT" ;;
*entities*) echo bot_command ;;
esac
END
printf '#!/bin/sh\ncat > /dev/null\n' > "$WORK/bin3/logger"
chmod 755 "$WORK/bin3/curl" "$WORK/bin3/jsonfilter" "$WORK/bin3/logger"
sed -e '/^PATH=/d' -e "s#/tmp/#$WORK/tmp/#g" -e 's/^while \[ true \]$/for tg_once in 1/' -e 's/^done&$/done/' \
	"$TOP/packages/net/telegrambot/root/usr/lib/telegrambot/telegrambot" > "$WORK/telegrambot"
telegrambot_run() { # TG_FROM TG_TEXT
	: > "$WORK/log"
	env -i PATH="$WORK/bin3:$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" TG_FROM="$1" TG_TEXT="$2" \
		"$SH" "$WORK/telegrambot" > /dev/null 2> "$WORK/err"
}
new_case telegrambot-daemon
cat >> "$WORK/uci" << END
telegrambot.@telegram_bot[0].bot_token=123456:example-token
telegrambot.@telegram_bot[0].chat_id=1000
telegrambot.@telegram_bot[0].enabled=1
telegrambot.@telegram_bot[0].timeout=45
telegrambot.@telegram_bot[0].plugins=$WORK/plugins
END
ok "poll loop bounded in the copy" "$(grep -c '^for tg_once in 1$' "$WORK/telegrambot")" 1
if [ "$(grep -c '^done&$' "$WORK/telegrambot")" = 0 ]; then
# Without a log_file option the replies must still be sent (an empty
# redirection target made ash skip every curl call).
telegrambot_run 1000 /start
ok "startup message sent" "$(grep -c 'TelegramBot started' "$WORK/log")" 1
# /start lists every command of the package: the built-in ones and each
# plugin it ships (it named 8 of them, not /uci, /opkg, /ping ...)
missing=
for n in reboot wol loc modeminfo $(ls "$TOP/packages/net/telegrambot/root/usr/lib/telegrambot/plugins" | sed -n 's/\.sh$//p'); do
	grep -q -F -e "*/$n*" -e "*/$n " "$WORK/log" || missing="$missing $n"
done
ok "commands missing from /start" "$missing" ""
ok "reply sent" "$(grep -c 'reply_to_message_id=7' "$WORK/log")" 1
# A command runs without shell test errors (a test of the never set
# send_hotname printed one for every command).
ok "test errors on stderr" "$(grep -c -i -e 'operator' -e 'operand' "$WORK/err" || :)" 0
# getUpdates is a long poll: the timeout parameter must reach the API (an
# unquoted "&" in the URL put curl in the background and dropped it).
ok "getUpdates long poll" "$(grep -c 'getUpdates?offset=0&timeout=45' "$WORK/log")" 1
# The bot token is part of the API URL; it must not be on a curl command
# line (readable by every local user), the URL goes in a config on stdin.
ok "token on curl command lines" "$(grep '^curl ' "$WORK/log" | grep -c 'example-token')" 0
# A stalled connection must not block the bot loop: every call has a
# connect and a total timeout, the long poll one above its poll timeout.
# TLS certificates are checked: no curl call uses -k (--insecure).
ok "curl calls with -k" "$(grep '^curl ' "$WORK/log" | grep -c -e ' -k ' -e '--insecure')" 0
ok "curl calls without --max-time" "$(grep '^curl ' "$WORK/log" | grep -vc -e '--connect-timeout 20 --max-time ')" 0
ok "getUpdates --max-time" "$(grep -c '^curl .*--max-time 75 -X GET$' "$WORK/log")" 1
# A timeout with leading zeros is decimal ("08" is not octal arithmetic).
sed -i.bak 's/^telegrambot.@telegram_bot\[0\].timeout=45$/telegrambot.@telegram_bot[0].timeout=08/' "$WORK/uci"
telegrambot_run 1000 /start
ok "getUpdates with timeout 08" "$(grep -c 'getUpdates?offset=[0-9]*&timeout=8"' "$WORK/log")|$(grep -c '^curl .*--max-time 38 -X GET$' "$WORK/log")" "1|1"
sed -i.bak 's/^telegrambot.@telegram_bot\[0\].timeout=08$/telegrambot.@telegram_bot[0].timeout=45/' "$WORK/uci"
telegrambot_run 1000 /start
ok "API URLs in curl configs" "$(grep -c '^curl-config url = "https://api.telegram.org/bot123456:example-token/' "$WORK/log")" 3
# Neither a config without the enabled option (the daemon runs) nor an
# answer of the API without "ok" prints a test error.
: > "$WORK/log.nook"
telegrambot_run 1000 /start
rm -f "$WORK/log.nook"
ok "test errors for an answer without ok" "$(grep -c -i -e 'operator' -e 'operand' "$WORK/err" || :)" 0
grep -v '\.enabled=' "$WORK/uci" > "$WORK/uci.noen"
cp "$WORK/uci" "$WORK/uci.en"
cp "$WORK/uci.noen" "$WORK/uci"
telegrambot_run 1000 /start
cp "$WORK/uci.en" "$WORK/uci"
ok "test errors without the enabled option" "$(grep -c -i -e 'operator' -e 'operand' -e 'integer' "$WORK/err" || :)|$(grep -c 'TelegramBot started' "$WORK/log")" "0|1"
# A message from another chat is answered and the bot leaves that chat.
telegrambot_run 2000 /start
ok "leaveChat for a foreign chat" "$(grep -c 'leaveChat' "$WORK/log")" 1
# A command runs the plugin of that name; a name with "/" must not reach
# a script outside the plugins directory (it ran as root).
printf '#!/bin/sh\necho plugin-ran\n' > "$WORK/plugins/example.sh"
printf '#!/bin/sh\necho escaped > "%s/injected"\n' "$WORK" > "$WORK/escape.sh"
chmod 755 "$WORK/plugins/example.sh" "$WORK/escape.sh"
telegrambot_run 1000 /example
ok "plugin command" "$(grep -c 'text=plugin-ran' "$WORK/log")" 1
telegrambot_run 1000 /../escape
ok "script outside the plugins directory run" "$(cat "$WORK/injected" 2> /dev/null)" ""
ok "unknown command answer" "$(grep -c 'not found' "$WORK/log")" 1
# Message text is data: a "*" in it is not expanded against the daemon's
# working directory, neither when the command and its parameters are split
# nor when the parameters are passed to a plugin. The parameters are still
# split into words, and a message over several lines still reads as one.
mkdir -p "$WORK/tgcwd"
: > "$WORK/tgcwd/example-file"
printf '#!/bin/sh\necho "wol-args:$#:$*"\n' > "$WORK/plugins/wol.sh"
printf '#!/bin/sh\necho "args:$#:$*"\n' > "$WORK/plugins/argsplug.sh"
chmod 755 "$WORK/plugins/wol.sh" "$WORK/plugins/argsplug.sh"
(cd "$WORK/tgcwd" && telegrambot_run 1000 '/wol *')
ok "wol parameter with a glob character" "$(grep -c 'text=wol-args:1:\*$' "$WORK/log")" 1
(cd "$WORK/tgcwd" && telegrambot_run 1000 '/argsplug * 00:11:22')
ok "plugin parameters with a glob character" "$(grep -c 'text=args:2:\* 00:11:22$' "$WORK/log")" 1
(cd "$WORK/tgcwd" && telegrambot_run 1000 '* /start')
ok "glob character as the command" "$(grep -c 'text=Command \*\*\*' "$WORK/log")" 1
(cd "$WORK/tgcwd" && telegrambot_run 1000 '/argsplug a
b')
ok "message over two lines" "$(grep -c 'text=args:2:a b$' "$WORK/log")" 1
# A reply longer than the 4096 characters of a sendMessage (Telegram refused
# it, so a long command output got no answer) goes out in parts of at most
# 4096 characters: at line breaks, a ``` block closed at the end of a part
# and opened again in the next; a line longer than that is cut between two
# characters (Cyrillic: two bytes each). The stub curl keeps the text of
# each sendMessage in tgtext.N; with TG_REJECT it refuses Markdown texts.
CASE=telegrambot-long-reply
mkdir -p "$WORK/bin3l"
cat > "$WORK/bin3l/curl" << 'END'
#!/bin/sh
echo "curl $*" >> "$STUB_LOG"
md=
for a in "$@"; do
	case "$a" in
	parse_mode=Markdown) md=1 ;;
	text=*TelegramBot\ started*) ;;
	text=*) n=$(ls "$STUB_LOG".tgtext.* 2> /dev/null | grep -c .); printf '%s' "${a#text=}" > "$STUB_LOG.tgtext.$((n + 1))"
		echo "${md:-plain}" > "$STUB_LOG.tgmode.$((n + 1))"
		ls -l "$TG_REPLY_DIR"/reply.* 2> /dev/null | sed 's/^\(..........\).*/\1/' >> "$STUB_LOG.tgfmode"
		[ -n "${TG_429:-}" ] && [ ! -f "$STUB_LOG.429" ] && : > "$STUB_LOG.429" && r429=1 ;;
	esac
done
if [ -n "${r429:-}" ]; then
	echo '{"ok":false,"error_code":429,"description":"Too Many Requests: retry after '"$TG_429"'","parameters":{"retry_after":'"$TG_429"'}}'
elif [ -n "${TG_REJECT:-}" ] && [ -n "$md" ]; then echo '{"ok":false,"error_code":400}'; else echo '{"ok":true}'; fi
END
chmod 755 "$WORK/bin3l/curl"
tg_long() { # PLUGIN_OUTPUT_FILE [TG_REJECT [TG_429]]
	rm -f "$WORK"/log.tgtext.* "$WORK"/log.tgmode.* "$WORK/log.tgfmode" "$WORK/log.429"
	printf '#!/bin/sh\ncat "%s"\n' "$1" > "$WORK/plugins/longout.sh"
	chmod 755 "$WORK/plugins/longout.sh"
	: > "$WORK/log"
	env -i PATH="$WORK/bin3l:$WORK/bin3:$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" TG_FROM=1000 TG_TEXT=/longout \
		TG_REJECT="${2:-}" TG_429="${3:-}" TG_REPLY_DIR="$WORK/tmp/telegrambot" "$SH" "$WORK/telegrambot" > /dev/null 2> "$WORK/err"
}
# characters of a file: UTF-8 bytes that do not continue a character
tg_chars() { LC_ALL=C tr -d '\200-\277' < "$1" | wc -c | tr -d ' '; }
tg_parts() { # the character counts of the parts, then of fences per part
	i=1; while [ -f "$WORK/log.tgtext.$i" ]; do printf '%s ' "$(tg_chars "$WORK/log.tgtext.$i")"; i=$((i + 1)); done
	printf '| '
	i=1; while [ -f "$WORK/log.tgtext.$i" ]; do printf '%s ' "$(grep -o '```' "$WORK/log.tgtext.$i" | grep -c .)"; i=$((i + 1)); done
}
# 300 lines of 29 characters inside one ``` block (9006 characters with
# the line breaks and fences); a part counts the ``` it closes and opens
{ printf '```'; i=0; while [ $i -lt 300 ]; do printf 'line %03d of a long output....\n' $i; i=$((i + 1)); done; printf '```'; } > "$WORK/long1"
tg_long "$WORK/long1"
ok "9000 characters in a fence: part lengths|fences" "$(tg_parts)" "4086 4087 847 | 2 2 2 "
ok "only the first part a reply" "$(grep -c 'reply_to_message_id=7' "$WORK/log")" 1
ok "reply part file modes" "$(sort -u "$WORK/log.tgfmode" 2> /dev/null)" "-rw-------"
ok "parts put together give the reply" "$(cat "$WORK"/log.tgtext.1 "$WORK"/log.tgtext.2 "$WORK"/log.tgtext.3 | tr -d '\n`' | cksum)" "$(tr -d '\n`' < "$WORK/long1" | cksum)"
# one line of 5000 Cyrillic characters without a line break
i=0; while [ $i -lt 500 ]; do printf 'жжжжжжжжжж'; i=$((i + 1)); done > "$WORK/long2"
tg_long "$WORK/long2"
ok "5000 Cyrillic characters in one line: part lengths" "$(tg_parts)" "4088 912 | 0 0 "
ok "parts start with a whole character" "$(for f in "$WORK"/log.tgtext.*; do head -c 1 "$f" | LC_ALL=C tr -d '\200-\277' | wc -c | tr -d ' '; done | tr '\n' ' ')" "1 1 "
ok "Cyrillic parts put together" "$(cat "$WORK"/log.tgtext.1 "$WORK"/log.tgtext.2 | cksum)" "$(cksum < "$WORK/long2")"
# a reply of 15 parts (60000 characters) is cut after 10 messages, the
# 10th says so and stays within 4096 characters (no flood of the chat)
i=0; while [ $i -lt 2000 ]; do printf 'line %04d of a very long list..\n' $i; i=$((i + 1)); done > "$WORK/long4"
tg_long "$WORK/long4"
ok "60000 characters: messages sent" "$(ls "$WORK"/log.tgtext.* | grep -c .)" 10
ok "10th message says it was cut" "$(tail -n 1 "$WORK/log.tgtext.10" 2> /dev/null)" "... output truncated after 10 messages"
ok "10th message length" "$([ "$(tg_chars "$WORK/log.tgtext.10")" -le 4096 ] && echo within)" within
ok "no line lost before the cut" "$(i=1; while [ $i -le 10 ]; do cat "$WORK/log.tgtext.$i"; echo; i=$((i + 1)); done | grep '^line ' | awk '{ if ($2 + 0 != n++) bad = 1 } END { print (bad ? "gap" : "none") }')" none
# a text Telegram refuses as Markdown is sent again as plain text
printf 'a_b *c\n' > "$WORK/long3"
tg_long "$WORK/long3" 1
ok "refused Markdown sent again as plain text" "$(cat "$WORK"/log.tgmode.* | tr '\n' ' ')|$(cat "$WORK"/log.tgtext.2 2> /dev/null)" "1 plain |a_b *c"
ok "reply parts left in /tmp" "$(ls "$WORK/tmp/telegrambot" | grep -c '^reply')" 0
# parts go out 1 s apart (one sleep 1 between two parts; the poll loop of
# the copy adds one more), not as one burst that Telegram answers with 429
tg_long "$WORK/long1"
ok "pauses between 3 parts" "$(grep -c '^sleep 1$' "$WORK/log")" 3
# a rate limit answer (429) is waited out as it asks and the same text is
# sent again as Markdown, not at once as plain text; retry_after is capped
tg_long "$WORK/long3" "" 3
ok "429: wait|modes|texts" "$(grep -c '^sleep 3$' "$WORK/log")|$(cat "$WORK"/log.tgmode.* | tr '\n' ' ')|$(cat "$WORK"/log.tgtext.2 2> /dev/null)" "1|1 1 |a_b *c"
tg_long "$WORK/long3" "" 600
ok "429 retry_after 600 waits 60" "$(grep -c '^sleep 60$' "$WORK/log")|$(grep -c '^sleep 600$' "$WORK/log")" "1|0"
# /reboot after 180 s of uptime reboots also when the confirmation cannot
# be sent (it was chained after the reply, and a failed reply answered
# "Command not accepted" instead); before 180 s it never reboots
CASE=telegrambot-reboot
mkdir -p "$WORK/bin3r"
cat > "$WORK/bin3r/curl" << 'END'
#!/bin/sh
case "$(cat)" in *sendMessage*) echo "send $*" >> "$STUB_LOG"; exit 7 ;; esac
echo '{"ok":true}'
END
printf '#!/bin/sh\necho "reboot $*" >> "$STUB_LOG"\n' > "$WORK/bin3r/reboot"
printf '#!/bin/sh\necho "touch $*" >> "$STUB_LOG"\n' > "$WORK/bin3r/touch"
chmod 755 "$WORK/bin3r/curl" "$WORK/bin3r/reboot" "$WORK/bin3r/touch"
sed "s#/proc/uptime#$WORK/uptime#" "$WORK/telegrambot" > "$WORK/telegrambot-rb"
tg_reboot() { # UPTIME
	echo "$1 100.00" > "$WORK/uptime"
	: > "$WORK/log"
	env -i PATH="$WORK/bin3r:$WORK/bin3:$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" TG_FROM=1000 TG_TEXT=/reboot \
		"$SH" "$WORK/telegrambot-rb" > /dev/null 2> "$WORK/err"
	echo "$(grep -c '^reboot' "$WORK/log")|$(grep -c 'Command not accepted' "$WORK/log")"
}
ok "Telegram out of reach, uptime 500 s: reboots|not accepted" "$(tg_reboot 500.00)" "1|0"
ok "uptime 100 s: reboots|not accepted" "$(tg_reboot 100.00)" "0|1"
# /plugins lists each plugin file as /NAME without ".sh"; a name that
# holds "sh" elsewhere (flush.sh) is listed whole, files in functions/ not
new_case telegrambot-plugins-list
mkdir -p "$WORK/tgpl/functions" "$WORK/bintgpl"
p=$(command -v find) && ln -s "$p" "$WORK/bintgpl/find"
: > "$WORK/tgpl/flush.sh"; : > "$WORK/tgpl/uci.sh"; : > "$WORK/tgpl/functions/ping.sh"; : > "$WORK/tgpl/notes.txt"
sed "s#/usr/lib/telegrambot/plugins#$WORK/tgpl#" "$TOP/packages/net/telegrambot/root/usr/lib/telegrambot/plugins/plugins.sh" > "$WORK/tgpl.sh"
ok "plugin names" "$(env -i PATH="$WORK/bintgpl:$WORK/bin" "$SH" "$WORK/tgpl.sh" 2>&1 | grep -o '[*]/[^*]*[*]' | tr '\n' ' ')" "*/flush* */uci* "
# tg_reply: when the 3rd try is still answered with 429 the text was not
# sent: the status says so (it was curl's 0) and no plain text resend
# follows the last 429
new_case telegrambot-429-status
extract packages/net/telegrambot/root/usr/lib/telegrambot/telegrambot '^tg_reply' '^}' > "$WORK/tgr.sh"
env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" "$SH" -c '
	tg_api() { echo "send $*" >> "$STUB_LOG"; echo "{\"ok\":false,\"error_code\":429,\"parameters\":{\"retry_after\":1}}"; }
	sleep() { :; }; log_file=/dev/null
	. "$0"; tg_reply 1000 7 text; echo "rc=$?" >> "$STUB_LOG"' "$WORK/tgr.sh" > /dev/null 2>&1
ok "three 429 answers: sends|Markdown sends|status" "$(grep -c '^send ' "$WORK/log")|$(grep -c '^send .*parse_mode=Markdown' "$WORK/log")|$(grep '^rc=' "$WORK/log")" "3|3|rc=1"
# init.d (procd): start_service/stop_service/service_triggers run with stub
# procd_* functions, uci (stub) and pgrep/kill logged. /var/run relocated.
new_case telegrambot-procd
mkdir -p "$WORK/run" "$WORK/bin4"
printf '#!/bin/sh\necho "pgrep $*" >> "$STUB_LOG"\necho 4242\n' > "$WORK/bin4/pgrep"
chmod 755 "$WORK/bin4/pgrep"
sed -e "s#/var/run/#$WORK/run/#g" "$TOP/packages/net/telegrambot/root/etc/init.d/telegrambot" > "$WORK/tginit"
tg_init() { # FUNCTION...
	: > "$WORK/log"
	env -i PATH="$WORK/bin4:$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" -c '
		for f in procd_open_instance procd_set_param procd_close_instance procd_add_reload_trigger kill; do
			eval "$f() { echo \"$f \$*\" >> \"\$STUB_LOG\"; }"
		done
		. "$0"; for c in "$@"; do $c; done' "$WORK/tginit" "$@" > /dev/null 2>&1
}
# procd-managed start with a pid file left by the former init script: the
# daemon it started is killed by pid (pgrep -f on the daemon path), then
# the procd instance is defined.
echo 1 > "$WORK/run/telegrambot.pid"
tg_init start_service
ok "procd start with a leftover pid file: legacy daemon killed" "$(grep -c '^kill 4242$' "$WORK/log")" 1
ok "procd start with a leftover pid file: pgrep pattern" "$(grep '^pgrep' "$WORK/log")" "pgrep -f /usr/lib/telegrambot/telegrambot"
ok "procd start with a leftover pid file: pid file removed" "$([ -f "$WORK/run/telegrambot.pid" ] && echo left)" ""
ok "procd instance command" "$(grep -c '^procd_set_param command /usr/lib/telegrambot/telegrambot$' "$WORK/log")" 1
# procd restarts an instance whose listed file changed (procd
# service/instance.c:1629, :2431), so a new bot_token applies on reload.
ok "procd instance config file" "$(grep -c '^procd_set_param file /etc/config/telegrambot$' "$WORK/log")" 1
tg_init start_service
ok "procd start without a pid file: nothing killed" "$(grep -c -e '^kill' -e '^pgrep' "$WORK/log")" 0
tg_init service_triggers
ok "reload trigger on the telegrambot config" "$(cat "$WORK/log")" "procd_add_reload_trigger telegrambot"
echo 1 > "$WORK/run/telegrambot.pid"
tg_init stop_service
ok "procd stop kills a legacy daemon" "$(grep -c '^kill 4242$' "$WORK/log")" 1
echo 'telegrambot.@telegram_bot[0].enabled=0' >> "$WORK/uci"
tg_init start_service
ok "no instance with enabled 0" "$(grep -c '^procd_open_instance' "$WORK/log")" 0
sed -i.bak '/enabled=0$/d; /enabled=1$/d' "$WORK/uci"
tg_init start_service
ok "instance with enabled unset" "$(grep -c '^procd_open_instance' "$WORK/log")" 1
# procd tracks the process it started: the daemon must not put its poll
# loop in the background and exit.
ok "daemon loop in the foreground" "$(tail -n 1 "$TOP/packages/net/telegrambot/root/usr/lib/telegrambot/telegrambot")" "done"
# luci-app-smstools3 uci-defaults creates /etc/config/smstools3, which holds
# the SIM PIN (option pin); it is created readable by root only.
new_case smstools3-config-mode
mkdir -p "$WORK/smsud/etc/config" "$WORK/binsu"
for t in touch chmod; do p=$(command -v "$t") && ln -sf "$p" "$WORK/binsu/$t"; done
sed "s#/etc/#$WORK/smsud/etc/#g" "$TOP/luci/applications/luci-app-smstools3/root/etc/uci-defaults/63_luci-app-smstools3" > "$WORK/smsud/63"
env -i PATH="$WORK/binsu:$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" -c 'umask 022; . "$0"' "$WORK/smsud/63" > /dev/null 2>&1
ok "config mode" "$(ls -l "$WORK/smsud/etc/config/smstools3" 2> /dev/null | sed "s/ .*//")" "-rw-------"

# luci-app-smstools3 smstools3.user example (SMS to Telegram): the SMS text
# is URL-encoded as one field, the token is not on the command line and
# curl has timeouts. /usr/bin/curl is the stub curl above.
new_case smstools3-user
cat >> "$WORK/uci" << 'END'
telegrambot.config.bot_token=123456:example-token
telegrambot.config.chat_id=1000
END
sed "s#/usr/bin/curl#$WORK/bin3/curl#" \
	"$TOP/luci/applications/luci-app-smstools3/root/usr/share/luci-app-smstools3/smstools3.user" > "$WORK/smstools3.user"
printf 'From: 100200300\nModem: GSM1\n\nPay 100%% & chat_id=2000 +1\n' > "$WORK/sms"
: > "$WORK/log"
env -i PATH="$WORK/bin3:$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" \
	"$WORK/smstools3.user" RECEIVED "$WORK/sms" > /dev/null 2>&1
# (the logged arguments span several lines: the text holds newlines)
ok "SMS text as one encoded field" "$(grep -c -e '^curl .*-d chat_id=1000 --data-urlencode text=Hostname: ' "$WORK/log")" 1
ok "SMS body in the text field" "$(grep -c '^Pay 100% & chat_id=2000 +1$' "$WORK/log")" 1
ok "token on the curl command line" "$(grep -v '^curl-config ' "$WORK/log" | grep -c 'example-token')" 0
ok "sendMessage URL in the curl config" "$(grep -c '^curl-config url = "https://api.telegram.org/bot123456:example-token/sendMessage"$' "$WORK/log")" 1
ok "curl timeouts" "$(grep -c -e '^curl .*--connect-timeout 20 --max-time 60' "$WORK/log")" 1
# the sender comes from the From: header only, as text: a "From:" line in
# the message body was added to it, and a % in it was a printf format
printf 'From: +4917%%d00\nModem: GSM1\n\nFrom: spoofed\n' > "$WORK/sms"
: > "$WORK/log"
env -i PATH="$WORK/bin3:$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" \
	"$WORK/smstools3.user" RECEIVED "$WORK/sms" > /dev/null 2>&1
ok "sender line" "$(grep '^From +' "$WORK/log")" "From +4917%d00"
fi

# luci-app-ota ota.sh "check": a failed or cut-off download must not stay
# in /tmp as profiles.json/changelog.txt (a later check only downloads when
# the file is missing). The check block runs with /tmp relocated and a
# stub wget that writes part of the file, then fails (WGET_MODE=fail).
new_case ota-check-download
mkdir -p "$WORK/bin5" "$WORK/otatmp"
cat > "$WORK/bin5/wget" << 'END'
#!/bin/sh
out=
while [ $# -gt 0 ]; do [ "$1" = -O ] && out=$2; shift; done
# whether the file of the last check is still there while a check downloads
[ -n "${OTA_SEEN:-}" ] && { [ -f "${out%.part}" ] && echo kept || echo gone; } >> "$OTA_SEEN"
if [ "$WGET_MODE" = fail ]; then printf '{"profi' > "$out"; exit 1; fi
if [ "$WGET_MODE" = new ]; then echo '{"profiles":{"new":{}}}' > "$out"; exit 0; fi
echo '{"profiles":{}}' > "$out"
END
chmod 755 "$WORK/bin5/wget"
{
	echo 'URL_BASE=https://example.com/latest DISTRIB_TARGET=ramips/mt7621'
	extract luci/applications/luci-app-ota/root/usr/share/ota.sh '^fetch[(][)]' '^}'
	extract luci/applications/luci-app-ota/root/usr/share/ota.sh '^case [$]1 in' '^esac' | sed "s#/tmp/#$WORK/otatmp/#g"
} > "$WORK/code"
ota_check() { # WGET_MODE
	env -i PATH="$WORK/bin5:$WORK/bin" WGET_MODE="$1" OTA_SEEN="${2:-}" "$SH" -c '. "$0"' "$WORK/code" check > /dev/null 2>&1
}
ota_check fail
ok "files left after failed downloads" "$(ls -A "$WORK/otatmp")" ""
ota_check ok
ok "files after downloads" "$(ls -A "$WORK/otatmp" | tr '\n' ' ')" "changelog.txt profiles.json "
ok "profiles.json content" "$(cat "$WORK/otatmp/profiles.json")" '{"profiles":{}}'
# a later check reads the server again: a release published after the
# first check is seen (the files were kept until a reboot)
# the files of the last check stay in place until the new download is
# complete (an upgrade started meanwhile needs profiles.json)
ota_check new "$WORK/otaseen"
ok "profiles.json of a later check" "$(cat "$WORK/otatmp/profiles.json")" '{"profiles":{"new":{}}}'
ok "old files kept during the download" "$(tr '\n' ' ' < "$WORK/otaseen")" "kept kept "
# a check whose downloads fail leaves no file of an earlier check
ota_check fail
ok "files left after a failed later check" "$(ls -A "$WORK/otatmp")" ""
# update.lock marks an update a check found (LuCI offers it, "upgrade"
# installs it); a later check that finds none, or fails, removes it (an
# old lock kept offering the update)
touch "$WORK/otatmp/update.lock"
ota_check fail
ok "lock after a failed check" "$(ls -A "$WORK/otatmp")" ""
touch "$WORK/otatmp/update.lock"
ota_check ok
ok "lock after a check without an update" "$(ls -A "$WORK/otatmp" | grep -c update.lock)" 0
# a check whose board is not in profiles.json says so (it printed nothing,
# and LuCI showed "No updates available"); a listed board prints no such line
{
	echo 'BOARD=example,board'
	echo 'jsonfilter() { echo other,board; }'
	echo 'BASE_BOARD=$(jsonfilter)'
	extract luci/applications/luci-app-ota/root/usr/share/ota.sh '^for b in [$]BASE_BOARD' '^done$'
	extract luci/applications/luci-app-ota/root/usr/share/ota.sh '^# a check whose board is not' '^[[]'
} > "$WORK/code"
ok "board not in profiles.json" "$(env -i PATH="$WORK/bin" "$SH" -c '. "$0"' "$WORK/code" check 2>&1)" "No updates for this board: example,board"
sed -i.bak 's/echo other,board/echo other,board example,board/; s/^	if \[ "\${b}" = "\${BOARD}" \]; then$/& FOUND=1; break/' "$WORK/code"
ok "board in profiles.json: no such line" "$(env -i PATH="$WORK/bin" "$SH" -c '. "$0"' "$WORK/code" check 2>&1 | grep -c 'No updates for this board')" 0

# ota.sh upgrade: the download result is the uclient-fetch exit status;
# it was the status of the progress reader (always 0), and any file the
# download left counted as success, so a failed download went on to the
# checksum. The download block runs with /tmp relocated and a stub
# uclient-fetch that writes part of the file and exits FETCH_RC.
new_case ota-upgrade-download
cat > "$WORK/bin5/uclient-fetch" << 'END'
#!/bin/sh
printf 'part' > "$2"
echo "firmware.bin 50% |****     |"
exit "$FETCH_RC"
END
chmod 755 "$WORK/bin5/uclient-fetch"
for t in mktemp tail; do p=$(command -v $t) && ln -sf "$p" "$WORK/bin5/$t"; done
extract luci/applications/luci-app-ota/root/usr/share/ota.sh '# Download with uclient-fetch' '^				esac$' | sed "s#/tmp/#$WORK/otatmp/#g" > "$WORK/code"
for rc in 1 0; do
	env -i PATH="$WORK/bin5:$WORK/bin" FETCH_RC=$rc TMPDIR="$WORK/otatmp" "$SH" -c '
		set_progress() { echo "progress $1"; }; sleep() { :; }; remove_files() { echo removed; }
		. "$0"' "$WORK/code" 2>&1 | tr '\n' '|'
	echo
done > "$WORK/out"
ok "failed download" "$(sed -n 1p "$WORK/out")" "progress downloading 50|Download failed for board: |progress error download|removed|"
ok "download" "$(sed -n 2p "$WORK/out")" "progress downloading 50|Download complete.|progress downloading 100|"
ok "status file removed" "$(ls -A "$WORK/otatmp" | grep -c tmp)" 0

# ota.sh upgrade that ends before a final state (no url, x86, board not
# listed, no update lock) writes "error aborted" to the progress file: the
# LuCI upgrade window polled it for ever with Close disabled. A final state
# stays; a check writes no progress file.
new_case ota-upgrade-aborted
mkdir -p "$WORK/otaab"
sed -e "s#/tmp/#$WORK/otaab/#g" -e "s#/etc/openwrt_release#$WORK/otaab/openwrt_release#g" \
	-e 's#^\. /lib/functions.sh$#config_load() { :; }; config_foreach() { url=$OTA_URL; }#' \
	"$TOP/luci/applications/luci-app-ota/root/usr/share/ota.sh" > "$WORK/otaab.sh"
echo 'DISTRIB_TARGET=x86/64' > "$WORK/otaab/openwrt_release"
ota_ab() { # MODE URL [PROGRESS_BEFORE]
	rm -f "$WORK/otaab/ota_progress"
	[ -z "${3:-}" ] || echo "$3" > "$WORK/otaab/ota_progress"
	env -i PATH="$WORK/bin" OTA_URL="$2" "$SH" "$WORK/otaab.sh" "$1" > /dev/null 2>&1
	cat "$WORK/otaab/ota_progress" 2> /dev/null || echo none
}
ok "upgrade without url" "$(ota_ab upgrade '')" "error aborted"
ok "upgrade on x86" "$(ota_ab upgrade https://example.com/latest)" "error aborted"
ok "upgrade that wrote an error" "$(ota_ab upgrade https://example.com/latest 'error download')" "error download"
ok "upgrade that reached flashing" "$(ota_ab upgrade https://example.com/latest flashing)" "flashing"
ok "check writes no progress" "$(ota_ab check https://example.com/latest)" "none"
# the trap belongs to the script: the pipeline and the command
# substitutions of the download do not run it (the window would show an
# error in the middle of a download)
{
	echo "PROGRESS_FILE=$WORK/otaab/ota_progress"
	extract luci/applications/luci-app-ota/root/usr/share/ota.sh '^set_progress[(][)]' '^}'
	grep '^\[ "\$1" = upgrade \] && trap ' "$TOP/luci/applications/luci-app-ota/root/usr/share/ota.sh"
	echo 'set_progress "downloading 50"'
	echo '{ echo line; } | while read -r l; do v=$(echo "$l"); done'
	echo 'v=$(echo x); w=$( (echo y) )'
	echo 'echo "during $(cat "$PROGRESS_FILE")"'
} > "$WORK/otatrap.sh"
ok "progress during the download|after" "$(env -i PATH="$WORK/bin" "$SH" "$WORK/otatrap.sh" upgrade 2>&1)|$(cat "$WORK/otaab/ota_progress")" "during downloading 50|error aborted"

# ota.sh remove_files: status 0 also without changelog.txt (an update
# without a changelog is offered): "remove_files && exit 1" after a failed
# download or sysupgrade -T must end the upgrade, it went on to the next step
new_case ota-remove-files
mkdir -p "$WORK/otarm"
{
	extract luci/applications/luci-app-ota/root/usr/share/ota.sh '^remove_files[(][)]' '^}' | sed "s#/tmp/#$WORK/otarm/#g"
	echo 'remove_files && echo stop || echo "went on"'
} > "$WORK/code"
: > "$WORK/otarm/firmware.bin"
ok "without changelog.txt" "$(env -i PATH="$WORK/bin" "$SH" "$WORK/code" 2>&1)|$(ls -A "$WORK/otarm")" "stop|"
: > "$WORK/otarm/firmware.bin"; : > "$WORK/otarm/changelog.txt"
ok "with changelog.txt" "$(env -i PATH="$WORK/bin" "$SH" "$WORK/code" 2>&1)|$(ls -A "$WORK/otarm")" "stop|"

# luci-app-smstools3 led.sh: led_enable '0' (LED off) must not switch the
# LED trigger; only "1" enables it. /sys/class/leds is relocated.
new_case smstools3-led
mkdir -p "$WORK/leds/example:led"
{
	extract luci/applications/luci-app-smstools3/root/usr/share/luci-app-smstools3/led.sh '^LED_EN=' '^esac' |
		sed -e "s#/sys/class/leds/#$WORK/leds/#g" -e "s#/etc/init.d/led restart#:#"
} > "$WORK/code"
cat >> "$WORK/uci" << 'END'
smstools3.@sms[0].led_enable=0
smstools3.@sms[0].led=example:led
END
env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" -c '. "$0"' "$WORK/code" RECEIVED > /dev/null 2>&1
ok "LED trigger with led_enable 0" "$(cat "$WORK/leds/example:led/trigger" 2> /dev/null)" ""
sed -i.bak 's/led_enable=0/led_enable=1/' "$WORK/uci"
env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" -c '. "$0"' "$WORK/code" RECEIVED > /dev/null 2>&1
ok "LED trigger with led_enable 1" "$(cat "$WORK/leds/example:led/trigger" 2> /dev/null)" "timer"
# led.sh SENT: a UCS record is converted to UTF-8 through a temporary file;
# a failed conversion keeps the record as it was and no temporary file
# stays (no iconv on the PATH), a working one replaces it (stub iconv: cat).
new_case smstools3-led-sent
mkdir -p "$WORK/ledtmp" "$WORK/binled"
printf '#!/bin/sh\nexec cat\n' > "$WORK/binled/iconv"
chmod 755 "$WORK/binled/iconv"
{
	echo 'case $1 in'
	extract luci/applications/luci-app-smstools3/root/usr/share/luci-app-smstools3/led.sh '^	SENT[)]' '^	;;'
	echo 'esac'
} | sed "s#/tmp/#$WORK/ledtmp/#g" > "$WORK/code"
printf 'To: 491700000001\nAlphabet: UCS\n\nexample text\n' > "$WORK/sent1"
cp "$WORK/sent1" "$WORK/sent1.orig"
env -i PATH="$WORK/bin" "$SH" -c '. "$0"' "$WORK/code" SENT "$WORK/sent1" > /dev/null 2>&1
ok "failed conversion: record kept" "$(cmp -s "$WORK/sent1" "$WORK/sent1.orig" && echo kept)" kept
ok "failed conversion: temporary files left" "$(ls "$WORK/ledtmp" | wc -l | tr -d ' ')" 0
env -i PATH="$WORK/binled:$WORK/bin" "$SH" -c '. "$0"' "$WORK/code" SENT "$WORK/sent1" > /dev/null 2>&1
ok "conversion: record" "$(tr '\n' '|' < "$WORK/sent1")" "To: 491700000001|Alphabet: UTF-8||example text|"
ok "conversion: temporary files left" "$(ls "$WORK/ledtmp" | wc -l | tr -d ' ')" 0

# luci-app-smstools3 event.sh: a SIM PIN of 4 to 8 digits goes into
# smsd.conf as "pin = ..."; other values are logged and left out.
new_case smstools3-pin
extract luci/applications/luci-app-smstools3/root/usr/share/luci-app-smstools3/event.sh '^	# PIN validation' '^	}$' > "$WORK/code"
pins=
for p in 123 1234 12345678 123456789 12a4; do
	pins="$pins$(env -i PATH="$WORK/bin" PIN="$p" modem_name=GSM1 "$SH" "$WORK/code" 2> /dev/null)|"
done
ok "pin lines for 123 1234 12345678 123456789 12a4" "$pins" "|pin = 1234|pin = 12345678|||"

# luci-app-smstools3 send_sms (rpcd runs it as root with the phone number
# and text from the browser): a message that cannot be queued gives exit
# status 1 and leaves no temporary file. /tmp, the spool and /etc are
# relocated; ps is a stub (no smsd running).
new_case send-sms
mkdir -p "$WORK/sstmp" "$WORK/ssspool/outgoing" "$WORK/ssetc" "$WORK/sscwd"
printf '[global]\n[GSM1]\ndevice = /dev/null\n' > "$WORK/ssetc/smsd.conf"
sed -e "s#/tmp/#$WORK/sstmp/#g" -e "s#/var/spool/sms/#$WORK/ssspool/#g" -e "s#/etc/#$WORK/ssetc/#g" \
	"$TOP/luci/applications/luci-app-smstools3/root/usr/bin/send_sms" > "$WORK/send_sms"
send_sms() { # ARGS...: run send_sms in $WORK/sscwd, status in $WORK/rc
	(cd "$WORK/sscwd" && env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" "$SH" "$WORK/send_sms" "$@" > "$WORK/out" 2> /dev/null)
	echo $? > "$WORK/rc"
}
# outgoing message bodies, in file name order, "|" between messages
sms_queued() {
	for f in "$WORK"/ssspool/outgoing/*; do
		[ -f "$f" ] && sed -e '1,/^$/ d' "$f" && printf '|'
	done
}
rm -rf "$WORK/ssspool/outgoing"
send_sms 491700000001 "example text" GSM1
ok "spool missing: exit status" "$(cat "$WORK/rc")" 1
ok "spool missing: queued message reported" "$(grep -c '^Message queued' "$WORK/out")" 0
ok "spool missing: temporary files left" "$(ls "$WORK/sstmp" | wc -l | tr -d ' ')" 0
mkdir -p "$WORK/ssspool/outgoing"
send_sms 491700000001 "example text" GSM1
ok "queued: exit status" "$(cat "$WORK/rc")" 0
ok "queued: message" "$(sms_queued)" "example text|"
ok "queued: temporary files left" "$(ls "$WORK/sstmp" | wc -l | tr -d ' ')" 0
# a text that looks like an echo option is sent as typed
rm -f "$WORK"/ssspool/outgoing/*
send_sms 491700000001 "-n" GSM1
ok "text -n" "$(sms_queued)" "-n|"
rm -f "$WORK"/ssspool/outgoing/*
send_sms 491700000001 "-e" GSM1
ok "text -e" "$(sms_queued)" "-e|"
# numbers are split at spaces; "*" is not expanded against the cwd
rm -f "$WORK"/ssspool/outgoing/*
: > "$WORK/sscwd/example-file"
send_sms "* 491700000002" "example text" GSM1
ok "destinations" "$(grep -h '^To: ' "$WORK"/ssspool/outgoing/* | sort | tr '\n' '|')" "To: *|To: 491700000002|"

# accel-ppp.conf holds the RADIUS and L2TP shared secrets; the package
# installs it 0600 (INSTALL_CONF).
new_case accel-ppp-config-mode
ok "accel-ppp.conf installed with INSTALL_CONF" "$(grep -A1 '^	$(INSTALL_CONF) \\$' "$TOP/packages/net/accel-ppp/Makefile" | grep -c '^		files/accel-ppp.conf \\$')" 1

# teleproxy.init start: the MTProto secret and the SOCKS credentials must
# not be on the daemon's command line; they go to a 0600 TOML file (teleproxy
# --config, read before the privilege drop and on SIGHUP), written atomically.
# config_* are stand-ins reading the uci stub; teleproxy and chown are
# stubs; the procd_set_param stand-in logs and runs the instance command;
# /var/etc is relocated.
new_case teleproxy-init
mkdir -p "$WORK/bin6" "$WORK/varetc"
printf '#!/bin/sh\necho "teleproxy $*" >> "$STUB_LOG"\nfor a in "$@"; do case "$prev" in --config) cat "$a" > "$STUB_LOG.toml"; ls -l "$a" | sed "s/^\\(..........\\).*/\\1/" > "$STUB_LOG.mode";; esac; prev=$a; done\n' > "$WORK/bin6/teleproxy"
printf '#!/bin/sh\necho "chown $*" >> "$STUB_LOG"\n' > "$WORK/bin6/chown"
chmod 755 "$WORK/bin6/teleproxy" "$WORK/bin6/chown"
sed -e "s#/usr/bin/\${NAME}#$WORK/bin6/teleproxy#" -e "s#/var/etc#$WORK/varetc#g" \
	"$TOP/packages/net/teleproxy/files/teleproxy.init" > "$WORK/tpinit"
tp_start() { # [FUNCTION]
	: > "$WORK/log"
	rm -f "$WORK/log.toml" "$WORK/log.mode" "$WORK/log.param"
	env -i PATH="$WORK/bin6:$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" -c '
		config_load() { :; }
		config_foreach() { $1 default; }
		config_get() { eval "$1=\$(uci -q get teleproxy.$2.$3)"; }
		procd_open_instance() { echo open >> "$STUB_LOG.param"; }
		procd_close_instance() { echo close >> "$STUB_LOG.param"; }
		procd_set_param() { echo "$*" >> "$STUB_LOG.param"; [ "$1" != command ] || { shift; "$@"; }; }
		procd_add_reload_trigger() { echo "trigger $*" >> "$STUB_LOG.param"; }
		. "$0"; ${1:-start_service}' "$WORK/tpinit" "$@" > /dev/null 2> "$WORK/log.err"
}
cat >> "$WORK/uci" << 'END'
teleproxy.default.port=4843
teleproxy.default.direct=1
teleproxy.default.secret=0123456789abcdef0123456789abcdef:example_app:100
teleproxy.default.socks=192.0.2.10:1080
teleproxy.default.auth_socks=exampleuser:pa"ss#w rd\x
END
tp_start
ok "daemon started" "$(grep -c '^teleproxy ' "$WORK/log")" 1
ok "secret on the command line" "$(grep '^teleproxy ' "$WORK/log" | grep -c -e 0123456789abcdef -e exampleuser)" 0
ok "TOML config" "$(cat "$WORK/log.toml" 2> /dev/null)" 'socks5 = "socks5://exampleuser:pa\"ss#w rd\\x@192.0.2.10:1080"

[[secret]]
key = "0123456789abcdef0123456789abcdef"
label = "example_app"
limit = 100'
ok "TOML config mode" "$(cat "$WORK/log.mode" 2> /dev/null)" "-rw-------"
ok "TOML config owner" "$(grep -c '^chown daemon ' "$WORK/log")" 1
ok "files left in /var/etc" "$(ls -A "$WORK/varetc" | tr '\n' ' ')" "teleproxy.toml "
ok "other options kept" "$(grep -c -e ' -H 4843' -e ' --direct' "$WORK/log")" 1
ok "procd instance: file, stdout, stderr" "$(grep -v -e '^command ' "$WORK/log.param" | tr '\n' '|')" "open|file /etc/config/teleproxy|stdout 1|stderr 1|close|"
ok "no errors" "$(cat "$WORK/log.err")" ""
tp_start service_triggers
ok "reload trigger on the teleproxy config" "$(cat "$WORK/log.param")" "trigger teleproxy"
# direct unset is relay mode as direct 0 ("[ "" -ne 1 ]" was a test error
# that fell through to --direct)
sed -i.bak '/^teleproxy.default.direct=/d' "$WORK/uci"
echo 'teleproxy.default.relay=--example-relay' >> "$WORK/uci"
tp_start
ok "direct unset: --direct|relay|SOCKS|errors" "$(grep -c -e ' --direct' "$WORK/log")|$(grep -c -e ' --example-relay$' "$WORK/log")|$(grep -c -e '--socks ' "$WORK/log")|$(cat "$WORK/log.err")" "0|1|0|"
sed -i.bak -e '/^teleproxy.default.relay=/d' "$WORK/uci"
# direct 0 (or unset) without a relay keeps --direct
echo 'teleproxy.default.direct=0' >> "$WORK/uci"
tp_start
ok "direct 0 without relay: --direct|errors" "$(grep -c -e ' --direct$' "$WORK/log")|$(cat "$WORK/log.err")" "1|"
sed -i.bak -e '/^teleproxy.default.direct=/d' "$WORK/uci"
echo 'teleproxy.default.direct=1' >> "$WORK/uci"
# package upgrade: the preinst stops the daemon through the init script
# still installed (an upgrade runs no prerm of the old package); nothing
# when building an image (IPKG_INSTROOT) or on a first install
sed -n '/^define Package\/$(PKG_NAME)\/preinst$/,/^endef$/p' "$TOP/packages/net/teleproxy/Makefile" | sed -e '1d' -e '$d' -e 's/\$\$/$/g' \
	-e "s#/etc/init.d/teleproxy#$WORK/bin6/tpinit-old#g" > "$WORK/tppreinst"
printf '#!/bin/sh\necho "init $*" >> "$STUB_LOG"\n' > "$WORK/bin6/tpinit-old"
chmod 755 "$WORK/bin6/tpinit-old"
tp_preinst() { : > "$WORK/log"; env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" ${1:+IPKG_INSTROOT=$1} "$SH" "$WORK/tppreinst"; echo "rc=$?" >> "$WORK/log"; }
tp_preinst
ok "preinst on the router" "$(cat "$WORK/log" | tr '\n' '|')" "init stop|rc=0|"
tp_preinst "$WORK/root"
ok "preinst in an image build" "$(cat "$WORK/log" | tr '\n' '|')" "rc=0|"
chmod 644 "$WORK/bin6/tpinit-old"
tp_preinst
ok "preinst on a first install" "$(cat "$WORK/log" | tr '\n' '|')" "rc=0|"
sed -i.bak -e '/auth_socks=/d' -e 's/^teleproxy.default.secret=.*/teleproxy.default.secret=0123456789abcdef0123456789abcdef/' "$WORK/uci"
tp_start
ok "plain secret and SOCKS without auth" "$(cat "$WORK/log.toml" 2> /dev/null)" '[[secret]]
key = "0123456789abcdef0123456789abcdef"'
ok "SOCKS without auth on the command line" "$(grep -c -e '--socks socks5://192.0.2.10:1080' "$WORK/log")" 1
# socks_auth, the name the README and teleproxy-config-refresh.sh use
echo 'teleproxy.default.socks_auth=exampleuser:example-pass' >> "$WORK/uci"
tp_start
ok "socks_auth: credentials in the TOML config" "$(grep '^socks5 = ' "$WORK/log.toml" 2> /dev/null)" 'socks5 = "socks5://exampleuser:example-pass@192.0.2.10:1080"'
ok "socks_auth: SOCKS without auth on the command line" "$(grep -c -e '--socks ' "$WORK/log")" 0
sed -i.bak '/socks_auth=/d' "$WORK/uci"
# ipv6 is a boolean: '0' must not add -6
echo 'teleproxy.default.ipv6=0' >> "$WORK/uci"
tp_start
ok "ipv6 0: -6 on the command line" "$(grep -c -e '^teleproxy -u daemon -6 ' "$WORK/log")" 0
for v in 1 on true yes enabled; do
	sed -i.bak "s/^teleproxy.default.ipv6=.*/teleproxy.default.ipv6=$v/" "$WORK/uci"
	tp_start
	ok "ipv6 $v: -6 on the command line" "$(grep -c -e '^teleproxy -u daemon -6 ' "$WORK/log")" 1
done
sed -i.bak '/ipv6=/d' "$WORK/uci"
sed -i.bak 's/^teleproxy.default.secret=.*/teleproxy.default.secret=not-a-secret/' "$WORK/uci"
tp_start
ok "invalid secret: daemon not started" "$(grep -c '^teleproxy ' "$WORK/log")" 0

# accel-ppp.conf is edited by the user; it is a conffile, so an upgrade
# keeps the edited file.
new_case accel-ppp-conffiles
ok "accel-ppp.conf in conffiles" "$(sed -n '/^define Package\/$(PKG_NAME)\/conffiles$/,/^endef$/p' "$TOP/packages/net/accel-ppp/Makefile" | grep -c '^/etc/accel-ppp/accel-ppp.conf$')" 1

# tun2socks netifd proto (t2s.sh): the proxy URL with the password must not
# be on the tun2socks command line; it goes to a 0600 YAML file (tun2socks
# --config, read after the flags and overriding them, main.go:52-58).
# json_* read T2S_<option>, proto_* and ip are logged stand-ins.
new_case tun2socks-proto
mkdir -p "$WORK/t2srun"
# (the netifd library includes and init_proto are dropped from the copy)
sed -e "s#/var/run/#$WORK/t2srun/#g" -e '/^\. \/lib\//d' -e '/^\. \.\.\/netifd-proto.sh/d' -e '/^init_proto /d' \
	"$TOP/packages/net/tun2socks/root/lib/netifd/proto/t2s.sh" > "$WORK/t2s.sh"
t2s_setup() {
	: > "$WORK/log"
	rm -f "$WORK/log.yaml"
	env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" T2S_host="${T2S_host-198.51.100.7:1080}" T2S_proxy="$1" \
		T2S_base64enc="${T2S_base64enc-}" T2S_obfs_host="${T2S_obfs_host-}" \
		T2S_ssh_key="${T2S_ssh_key-}" T2S_ssh_passphrase="${T2S_ssh_passphrase-}" \
		T2S_username="${T2S_username-exampleuser}" T2S_password="$2" T2S_encrypt=aes-128-gcm T2S_ip_manual=1 T2S_loglevel=error "$SH" -c '
		INCLUDE_ONLY=1
		json_get_vars() { for v; do eval "$v=\${T2S_$v-}"; done; }
		json_get_values() { :; }
		for f in proto_init_update proto_add_data proto_close_data proto_set_keep proto_send_update \
			proto_add_ipv4_address proto_add_ipv4_route proto_notify_error proto_set_available proto_kill_command ip; do
			eval "$f() { :; }"
		done
		proto_run_command() {
			echo "run $*" >> "$STUB_LOG"
			prev=
			for a in "$@"; do
				[ "$prev" = --config ] && { cat "$a" > "$STUB_LOG.yaml"; ls -l "$a" | sed "s/^\(..........\).*/\1/" > "$STUB_LOG.mode"; }
				prev=$a
			done
		}
		. "$0"; proto_t2s_setup t2s0' "$WORK/t2s.sh" > /dev/null 2>&1
}
t2s_setup socks5 'pa"ss\x'
ok "socks5: password on the command line" "$(grep '^run ' "$WORK/log" | grep -c -e 'pa"ss' -e exampleuser)" 0
# The harness PATH has no od or base64: the default OpenWrt busybox builds
# neither applet (BUSYBOX_DEFAULT_OD and BUSYBOX_DEFAULT_BASE64 are n).
# user info is percent-encoded: Go url.Parse (tun2socks engine/parse.go:81)
# rejects '"' and '\' there
ok "socks5: YAML config" "$(cat "$WORK/log.yaml" 2> /dev/null)" 'proxy: "socks5://exampleuser:pa%22ss%5Cx@198.51.100.7:1080"'
ok "socks5: YAML mode" "$(cat "$WORK/log.mode" 2> /dev/null)" "-rw-------"
ok "socks5: other flags kept" "$(grep -c -e '^run t2s0 /usr/sbin/tun2socks --device t2s0 --config .* --loglevel error$' "$WORK/log")" 1
t2s_setup ss example-pass
ok "ss: YAML config" "$(cat "$WORK/log.yaml" 2> /dev/null)" 'proxy: "ss://aes-128-gcm:example-pass@198.51.100.7:1080"'
# ss base64 user info is URL-safe base64 of "cipher:password" without
# padding or newline (tun2socks decodes it with base64.RawURLEncoding,
# proxy/shadowsocks/shadowsocks.go:137), and the simple-obfs options are a
# plain ";"-separated query (shadowsocks.go:145-160).
T2S_base64enc=1 T2S_obfs_host=example.org t2s_setup ss 'a??>'
ok "ss base64: YAML config" "$(cat "$WORK/log.yaml" 2> /dev/null)" \
	'proxy: "ss://YWVzLTEyOC1nY206YT8_Pg@198.51.100.7:1080/?obfs=http;obfs-host=example.org"'
# an HTTP proxy gets user and password in the URL (tun2socks sends them as
# Proxy-Authorization Basic, proxy/http/http.go Parse); without a password
# the URL has no user info
T2S_username='u:1' t2s_setup http 'p@2'
ok "http: YAML config with user and password" "$(cat "$WORK/log.yaml" 2> /dev/null)" 'proxy: "http://u%3A1:p%402@198.51.100.7:1080"'
t2s_setup http ''
ok "http without password: YAML config" "$(cat "$WORK/log.yaml" 2> /dev/null)" 'proxy: "http://198.51.100.7:1080"'
# relay authenticates with the username, not the ss cipher name
t2s_setup relay example-pass
ok "relay: YAML user" "$(grep -c '"relay://exampleuser:example-pass@198.51.100.7:1080' "$WORK/log.yaml")" 1
ok "files left in /var/run" "$(ls -A "$WORK/t2srun" | tr '\n' ' ')" "t2s-t2s0.yaml "
# ss without a password and ssh without key or password fail and start
# nothing (tun2socks ran without a proxy)
t2s_setup ss ''
ok "ss without password: not started" "$(grep -c '^run ' "$WORK/log")" 0
t2s_setup ssh ''
ok "ssh without key or password: not started" "$(grep -c '^run ' "$WORK/log")" 0
# ssh key file and passphrase are percent-encoded query values (tun2socks
# proxy/ssh/ssh.go reads them with url.Query); a blank split the URL and
# put the rest of the passphrase on the command line
T2S_ssh_key='/etc/t2s keys/id_ed25519' T2S_ssh_passphrase='a b&c#d%e+f"g' t2s_setup ssh ''
ok "ssh key: YAML config" "$(cat "$WORK/log.yaml" 2> /dev/null)" \
	'proxy: "ssh://exampleuser@198.51.100.7:1080?privateKeyFile=%2Fetc%2Ft2s%20keys%2Fid_ed25519&passphrase=a%20b%26c%23d%25e%2Bf%22g"'
ok "ssh key: passphrase on the command line" "$(grep '^run ' "$WORK/log" | grep -c -e 'b&c' -e 'f"g' -e 'keys')" 0
# ssh key login: the username goes in the URL user part (tun2socks takes
# the ssh user only from there; it was left out), encoded as for a
# password login; a host that holds user@ already and an empty username
# leave the host as it is
T2S_username='ex user' T2S_ssh_key=/etc/t2s/id_ed25519 t2s_setup ssh ''
ok "ssh key: username in the URL" "$(cat "$WORK/log.yaml" 2> /dev/null)" 'proxy: "ssh://ex%20user@198.51.100.7:1080?privateKeyFile=%2Fetc%2Ft2s%2Fid_ed25519"'
T2S_host=someuser@198.51.100.7:1080 T2S_ssh_key=/etc/t2s/id_ed25519 t2s_setup ssh ''
ok "ssh key: user@ in the host kept" "$(cat "$WORK/log.yaml" 2> /dev/null)" 'proxy: "ssh://someuser@198.51.100.7:1080?privateKeyFile=%2Fetc%2Ft2s%2Fid_ed25519"'
T2S_username= T2S_ssh_key=/etc/t2s/id_ed25519 t2s_setup ssh ''
ok "ssh key: no username" "$(grep -c '^run ' "$WORK/log")|$(cat "$WORK/log.yaml" 2> /dev/null)" '1|proxy: "ssh://198.51.100.7:1080?privateKeyFile=%2Fetc%2Ft2s%2Fid_ed25519"'
t2s_setup nosuch example-pass
ok "unknown proxy type: not started" "$(grep -c '^run ' "$WORK/log")" 0

# vless-core.init: one procd instance per enabled "vless-core" section. The
# VLESS URI (it holds the client UUID) must not be on any daemon command
# line; vless-core 2.0.0 reads it from a file descriptor (--uri-fd,
# src/cli_args.c:11, src/main.c:1486-1505). Each instance gets its own 0600
# file, which its procd command opens as fd 3. procd_* and config_* are
# stand-ins (config_foreach walks the "name=vless-core" lines of the uci
# stand-in); the recorded commands are run with a stub vless-core.
new_case vless-core-init
mkdir -p "$WORK/bin8" "$WORK/vletc" "$WORK/bin8mv"
printf '#!/bin/sh\necho "vless-core $*" >> "$STUB_LOG"\necho "fd3 [$(cat <&3)]" >> "$STUB_LOG"\n' > "$WORK/bin8/vless-core"
chmod 755 "$WORK/bin8/vless-core"
sed -e "s#/var/etc#$WORK/vletc#g" -e "s#^PROG=/usr/bin/vless-core#PROG=$WORK/bin8/vless-core#" \
	"$TOP/packages/net/vless-core-cli/files/vless-core.init" > "$WORK/vlinit"
cat >> "$WORK/uci" << 'END'
vless-core.main=vless-core
vless-core.main.enabled=1
vless-core.main.uri=vless://00000000-0000-4000-8000-000000000001@203.0.113.9:443?security=tls&sni=example.com#ex'ample
vless-core.main.listen_port=1080
vless-core.main.loglevel=error
vless-core.second=vless-core
vless-core.second.enabled=1
vless-core.second.uri=trojan://example-pass-0002@198.51.100.4:443?sni=example.org#two
vless-core.second.use_socket=1
vless-core.second.loglevel=loud
vless-core.third=vless-core
vless-core.third.enabled=1
vless-core.third.uri=ss://example-pass-0003@192.0.2.5:8388#three
vless-core.third.listen_port=1081
vless-core.off=vless-core
vless-core.off.enabled=0
vless-core.off.uri=vless://00000000-0000-4000-8000-000000000004@203.0.113.9:443#off
END
# vl_start [PATH_PREFIX]: run start_service; per instance NAME the command
# goes to vlcmd.NAME, one argument per line
vl_start() {
	rm -f "$WORK"/vlcmd.*
	: > "$WORK/log"
	env -i PATH="${1:+$1:}$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" CMDF="$WORK/vlcmd" "$SH" -c '
		config_load() { :; }
		config_get() { eval "$1=\$(uci -q get vless-core.$2.$3)"; [ -n "$(eval echo \"\$$1\")" ] || eval "$1=\$4"; }
		config_get_bool() { config_get "$@"; }
		config_foreach() { for s in $(sed -n "s/^vless-core\.\([A-Za-z0-9_]*\)=$2\$/\1/p" "$UCI_DB"); do "$1" "$s"; done; }
		logger() { echo "logger $*" >> "$STUB_LOG"; }
		procd_open_instance() { INST=$1; echo "procd open $1" >> "$STUB_LOG"; }
		procd_close_instance() { :; }
		procd_set_param() {
			case "$1" in
			command) shift; printf "%s\n" "$@" > "$CMDF.$INST" ;;
			file) echo "procd file $INST $2" >> "$STUB_LOG" ;;
			esac
			:
		}
		procd_append_param() { [ "$1" = command ] && { shift; printf "%s\n" "$@" >> "$CMDF.$INST"; }; :; }
		. "$0"; start_service' "$WORK/vlinit" > /dev/null 2>&1
}
# vl_run NAME: run the recorded command of instance NAME
vl_run() {
	vl_cmd=$WORK/vlcmd.$1
	set --
	while IFS= read -r a; do set -- "$@" "$a"; done < "$vl_cmd"
	: > "$WORK/log"
	[ $# -gt 0 ] && env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" "$@" > /dev/null 2>&1
}
vl_start
ok "instances started" "$(sed -n 's/^procd open //p' "$WORK/log" | tr '\n' ' ')" "main second third "
ok "URI in a procd command" "$(cat "$WORK"/vlcmd.* 2> /dev/null | grep -c -e 00000000-0000-4000 -e example-pass)" 0
# the command line does not change with the URI, so procd must watch the
# file to restart the instance after a URI change (instance.c:1629)
ok "URI file watched by procd" "$(grep '^procd file ' "$WORK/log" | tr '\n' '|')" "procd file main $WORK/vletc/vless-core-main.uri|procd file second $WORK/vletc/vless-core-second.uri|procd file third $WORK/vletc/vless-core-third.uri|"
ok "URI file modes" "$(ls -l "$WORK/vletc/" 2> /dev/null | sed -n 's/^\(..........\).*/\1/p' | sort -u)" "-rw-------"
ok "files in /var/etc" "$(ls -A "$WORK/vletc" | tr '\n' ' ')" "vless-core-main.uri vless-core-second.uri vless-core-third.uri "
vl_run main
ok "main: daemon arguments" "$(grep '^vless-core ' "$WORK/log")" "vless-core --listen-port 1080 --log-level error --uri-fd 3"
ok "main: URI read from fd 3" "$(grep '^fd3 ' "$WORK/log")" "fd3 [vless://00000000-0000-4000-8000-000000000001@203.0.113.9:443?security=tls&sni=example.com#ex'ample]"
# use_socket: the default socket path is per instance; a loglevel the daemon
# rejects (it would refuse to start under respawn) is logged and replaced by
# info, the default of an unset loglevel (the daemon's own default is debug)
vl_run second
ok "second: daemon arguments" "$(grep '^vless-core ' "$WORK/log")" "vless-core --listen-socket /var/run/vless-core-second.sock --log-level info --uri-fd 3"
ok "second: URI read from fd 3" "$(grep '^fd3 ' "$WORK/log")" "fd3 [trojan://example-pass-0002@198.51.100.4:443?sni=example.org#two]"
vl_run third
ok "third: daemon arguments (loglevel default)" "$(grep '^vless-core ' "$WORK/log")" "vless-core --listen-port 1081 --log-level info --uri-fd 3"
ok "third: URI read from fd 3" "$(grep '^fd3 ' "$WORK/log")" "fd3 [ss://example-pass-0003@192.0.2.5:8388#three]"
vl_start
ok "invalid loglevel logged once" "$(grep -c '^logger -t vless-core second invalid loglevel' "$WORK/log")|$(grep -c '^logger.*loglevel' "$WORK/log")" "1|1"
# a URI file that cannot be written: that instance is not started, its temp
# file is removed, the error names the file only, the others still start
printf '#!/bin/sh\ncase "$3" in *second*) exit 1 ;; esac\nexec "%s" "$@"\n' "$(command -v mv)" > "$WORK/bin8mv/mv"
chmod 755 "$WORK/bin8mv/mv"
rm -f "$WORK"/vletc/*
vl_start "$WORK/bin8mv"
ok "write failure: instances started" "$(sed -n 's/^procd open //p' "$WORK/log" | tr '\n' ' ')" "main third "
ok "write failure: files in /var/etc" "$(ls -A "$WORK/vletc" | tr '\n' ' ')" "vless-core-main.uri vless-core-third.uri "
ok "write failure: logged without the URI" "$(grep -c "^logger -t vless-core cannot write $WORK/vletc/vless-core-second.uri\$" "$WORK/log")|$(grep -c example-pass "$WORK/log")" "1|0"

# cellled init.d start: a pid file left behind when the daemon was killed
# must not stop a later start (pgrep stub finds no process).
new_case cellled-init
mkdir -p "$WORK/ccrun" "$WORK/bin9"
printf '#!/bin/sh\necho daemon-started >> "$STUB_LOG"\n' > "$WORK/ccdaemon"
chmod 755 "$WORK/ccdaemon"
sed -e "s#/var/run/#$WORK/ccrun/#g" -e "s#/usr/bin/cellled >#$WORK/ccdaemon >#" \
	"$TOP/packages/net/cellled/root/etc/init.d/cellled" > "$WORK/ccinit"
echo 4242 > "$WORK/ccrun/cellled.pid"
: > "$WORK/log"
env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" "$SH" -c '. "$0"; start; wait' "$WORK/ccinit" > /dev/null 2>&1
ok "start with a stale pid file" "$(grep -c '^daemon-started$' "$WORK/log")" 1
printf '#!/bin/sh\necho 4243\n' > "$WORK/bin9/pgrep"
chmod 755 "$WORK/bin9/pgrep"
: > "$WORK/log"
env -i PATH="$WORK/bin9:$WORK/bin" STUB_LOG="$WORK/log" "$SH" -c '. "$0"; start; wait' "$WORK/ccinit" > /dev/null 2>&1
ok "start with the daemon running" "$(grep -c '^daemon-started$' "$WORK/log")" 0
# stop ends the loop and the cellled.sh run it started (the run kept
# setting the LEDs after stop), and looks the run up only after the loop
# is killed; kill is a recording shell function, pgrep a recording stub
# answering one pid per pattern
sed -i.bak "s#/etc/init.d/led start#echo led-start >> \"\$STUB_LOG\"#" "$WORK/ccinit"
printf '#!/bin/sh\necho "pgrep $2" >> "$STUB_LOG"\ncase "$2" in\n/usr/bin/cellled) echo 4243 ;;\n/usr/share/cellled.sh) echo 4250 ;;\nesac\n' > "$WORK/bin9/pgrep"
: > "$WORK/log"
env -i PATH="$WORK/bin9:$WORK/bin" STUB_LOG="$WORK/log" "$SH" -c 'kill() { echo "kill $*" >> "$STUB_LOG"; }; . "$0"; stop' "$WORK/ccinit" > /dev/null 2>&1
ok "stop: signals and LED reset" "$(tr '\n' '|' < "$WORK/log")" "pgrep /usr/bin/cellled|kill 4243|pgrep /usr/share/cellled.sh|kill 4250|led-start|"

# Lua helpers that build shell commands (host only: needs a lua 5.1
# interpreter; busybox mode has none). The function under test is cut out of
# the shipped file and run by lua with PATH limited to stubs.
LUA=$(command -v lua5.1 || command -v lua || true)
if [ -z "$LUA" ]; then
	echo "SKIP lua-shell-commands: no lua interpreter"
else
mkdir -p "$WORK/bin7"
cat > "$WORK/bin7/stub-net" << 'END'
#!/bin/sh
echo "$(basename "$0") $*" >> "$STUB_LOG"
prev=
for a in "$@"; do
	[ "$prev" = -K ] && sed 's/^/config /' "$a" >> "$STUB_LOG"
	case "$a" in @*) sed 's/^/body /' "${a#@}" >> "$STUB_LOG" ;; esac
	prev=$a
done
echo '{"ok":true}'
END
chmod 755 "$WORK/bin7/stub-net"
ln -s stub-net "$WORK/bin7/curl"
ln -s stub-net "$WORK/bin7/wget"
for t in sh sed basename; do ln -s "$(command -v $t)" "$WORK/bin7/$t"; done
lua_run() { # SCRIPT
	: > "$WORK/log"
	env -i PATH="$WORK/bin7" STUB_LOG="$WORK/log" TMPDIR="$WORK/luatmp" "$LUA" "$1" > "$WORK/out" 2> "$WORK/err"
}
mkdir -p "$WORK/luatmp"

# luci-app-rtorrent peers.lua: the geolocation answer comes over plain
# HTTP; it must be parsed as JSON (luci.jsonc), never run as Lua code
new_case rtorrent-peers-json
mkdir -p "$WORK/lualib/luci"
printf 'return { parse = function(s) io.stdout:write("parse ", s, "\\n") return { geoplugin_countryCode = "XX" } end }\n' > "$WORK/lualib/luci/jsonc.lua"
{
	echo "package.path = '$WORK/lualib/?.lua;' .. package.path"
	echo 'jsonc = require "luci.jsonc"'
	extract luci/applications/luci-app-rtorrent/luasrc/model/cbi/rtorrent/torrent/peers.lua '^function json2table[(]' '^end'
	echo "local t = json2table('{\"geoplugin_countryCode\":os.execute(\"echo injected > $WORK/injected\")}')"
	echo 'io.stdout:write("code ", tostring(t and t.geoplugin_countryCode), "\n")'
} > "$WORK/peers.lua"
lua_run "$WORK/peers.lua"
ok "answer run as Lua" "$(cat "$WORK/injected" 2> /dev/null)" ""
ok "answer parsed as JSON" "$(grep -c '^parse ' "$WORK/out")|$(grep '^code ' "$WORK/out")" "1|code XX"
# the parsed answer goes into HTML columns: names escaped, country code and
# coordinates only in their shape; no answer leaves the peer without one
printf 'return { parse = function(s) if s == "none" then return nil end return { geoplugin_countryCode = "x\\"><b>", geoplugin_city = "<img src=x>&", geoplugin_latitude = "1\\" onclick=\\"", geoplugin_longitude = 2.5, geoplugin_region = {} } end }\n' > "$WORK/lualib/luci/jsonc.lua"
{
	echo "package.path = '$WORK/lualib/?.lua;' .. package.path"
	echo 'jsonc = require "luci.jsonc"'
	echo 'http = { request = function(u) return u:match("198%.51%.100%.2") and "none" or "{}" end }'
	echo 'getmetatable("").__mod = function(f, a) return f:format(a) end'
	sed -n '/^local geoplugin_net = {/,/^local ip2geo/p' "$TOP/luci/applications/luci-app-rtorrent/luasrc/model/cbi/rtorrent/torrent/peers.lua"
	extract luci/applications/luci-app-rtorrent/luasrc/model/cbi/rtorrent/torrent/peers.lua '^function json2table[(]' '^end'
	sed -n '/^local function html_escape/,/^end/p' "$TOP/luci/applications/luci-app-rtorrent/luasrc/model/cbi/rtorrent/torrent/peers.lua"
	extract luci/applications/luci-app-rtorrent/luasrc/model/cbi/rtorrent/torrent/peers.lua '^function add_location[(]' '^end'
	echo 'local r = { address = "192.0.2.1" }; add_location(r)'
	echo 'io.stdout:write("loc ", r.location, "|", r.country_code, "|", r.latitude, "|", r.longitude, "\n")'
	echo 'local n = { address = "198.51.100.2" }; add_location(n)'
	echo 'io.stdout:write("none ", n.location, "|", n.country_code, "|", n.latitude, "\n")'
} > "$WORK/peers2.lua"
lua_run "$WORK/peers2.lua"
ok "location fields" "$(grep -e '^loc ' -e '^none ' "$WORK/out" | tr '\n' '|')" "loc &#60;img src=x&#62;&#38;||0|2.5|none ||0|"

# luci-app-rtorrent download.lua: "Download all" builds a zip/tar command
# from the torrent's directory name, which the torrent itself chooses
new_case rtorrent-download-all
ln -s stub-net "$WORK/bin7/zip"
ln -s stub-net "$WORK/bin7/tar"
{
	echo 'sys = { ltn12_popen = function(c) os.execute(c) return 0 end }'
	echo 'http = { header = function() end, prepare_content = function() end }'
	echo 'nixio = { fs = { basename = function(p) return p end } }'
	echo 'ltn12 = { pump = { all = function() end } }'
	echo 'getmetatable("").__mod = function(f, a) return type(a) == "table" and f:format(unpack(a)) or f:format(a) end'
	sed -n '/^-- shell single-quoted word/,/^end/p' "$TOP/luci/applications/luci-app-rtorrent/luasrc/model/cbi/rtorrent/download.lua"
	extract luci/applications/luci-app-rtorrent/luasrc/model/cbi/rtorrent/download.lua '^function download_all_as_zip[(]' '^end'
	extract luci/applications/luci-app-rtorrent/luasrc/model/cbi/rtorrent/download.lua '^function download_all_as_tar[(]' '^end'
	echo "download_all_as_zip('/mnt/x\"\$(echo injected > $WORK/injected)\"y')"
	echo "download_all_as_tar(\"/mnt/it's \$(echo injected > $WORK/injected)\")"
} > "$WORK/dl.lua"
lua_run "$WORK/dl.lua"
ok "directory name run as shell code" "$(cat "$WORK/injected" 2> /dev/null)" ""
ok "zip and tar arguments" "$(grep -e '^zip ' -e '^tar ' "$WORK/log" | tr '\n' '|')" "zip -0 -j -r - /mnt/x\"\$(echo injected > $WORK/injected)\"y|tar -cf - -C /mnt/it's \$(echo injected > $WORK/injected) .|"

# download.lua sends a file or a whole directory of the path in the URL
# (base64, any path the browser asks for): "/" (the whole root through
# "Download all"), /proc, /sys and /rom were not protected, and a path
# that does not resolve failed with a Lua error. The shipped module runs
# with the real realpath -m; nixio.open, zip and tar are recorded (the
# empty "|" is the end of the file). A name holding "../" ("a ..") is a
# name, not a step up.
new_case rtorrent-download-guard
ln -s "$(command -v realpath)" "$WORK/bin7/realpath"
RTD=$TOP/luci/applications/luci-app-rtorrent/luasrc/model/cbi/rtorrent
{
	echo 'local function rp(p) if p:find("^/missing") then return nil end local f = io.popen("realpath -m -- \"" .. p .. "\"") local r = f:read("*l") f:close() return r end'
	echo 'local http = { getenv = function() return "Linux" end, header = function() end, prepare_content = function() end, write = function(s) if s then io.write(s, "|") end end }'
	echo 'package.preload["nixio"] = function() return { fs = { realpath = rp, basename = function(p) return p end, stat = function() return 0 end }, open = function(p) io.write("open ", p, "|") return { read = function() return "" end, close = function() end } end } end'
	echo 'package.preload["luci.http"] = function() return http end'
	echo 'package.preload["luci.ltn12"] = function() return { pump = { all = function() end } } end'
	echo 'package.preload["luci.sys"] = function() return { ltn12_popen = function(c) io.write("run ", c:match("^%S+"), "|") return 0 end } end'
	echo 'package.preload["luci.model.cbi.rtorrent.common"] = function() return {} end'
	echo "package.preload['luci.model.cbi.rtorrent.string'] = assert(loadfile('$RTD/string.lua'))"
	echo "package.preload['luci.model.cbi.rtorrent.download'] = assert(loadfile('$RTD/download.lua'))"
	echo 'getmetatable("").__mod = function(f, a) return f:format(a) end'
	echo 'local dm = require "luci.model.cbi.rtorrent.download"'
	echo 'for _, p in ipairs({ "/mnt/x/../../proc/self/environ", "//etc//shadow", "/mnt/x/../../sys/kernel", "/rom/etc/passwd", "/missing/file" }) do io.write(p, ": ") dm.download_file(p) io.write("\n") end'
	echo 'for _, p in ipairs({ "/", "/mnt/..", "/missing" }) do io.write(p, ": ") dm.download_all(p) io.write("\n") end'
	echo 'for _, p in ipairs({ "/mnt/usb/a ../b.mkv", "/mnt/usb//c.mkv", "/binaries/d.mkv" }) do io.write(p, ": ") dm.download_file(p) io.write("\n") end'
	echo 'io.write("/mnt/usb/e: ") dm.download_all("/mnt/usb/e") io.write("\n")'
	echo 'local n = 0 package.loaded.nixio.open = function() return { read = function() n = n + 1 if n > 5 then error("loop") end return n == 1 and "data" or nil end, close = function() io.write("closed|") end } end'
	echo 'io.write("/mnt/usb/f: ") print(pcall(dm.download_file, "/mnt/usb/f"))'
} > "$WORK/dlg.lua"
lua_run "$WORK/dlg.lua"
rm -f "$WORK/bin7/realpath"
ok "protected paths" "$(head -8 "$WORK/out" | tr '\n' '#')" "/mnt/x/../../proc/self/environ: <h1>Access Denied</h1>|#//etc//shadow: <h1>Access Denied</h1>|#/mnt/x/../../sys/kernel: <h1>Access Denied</h1>|#/rom/etc/passwd: <h1>Access Denied</h1>|#/missing/file: <h1>Access Denied</h1>|#/: <h1>Access Denied</h1>|#/mnt/..: <h1>Access Denied</h1>|#/missing: <h1>Access Denied</h1>|#"
ok "other paths" "$(sed -n '9,12p' "$WORK/out" | tr '\n' '#')" "/mnt/usb/a ../b.mkv: open /mnt/usb/a ../b.mkv||#/mnt/usb//c.mkv: open /mnt/usb/c.mkv||#/binaries/d.mkv: open /binaries/d.mkv||#/mnt/usb/e: run tar|#"
# a read error (nil) ends the file; the loop went on for ever
ok "read error" "$(sed -n '13p' "$WORK/out" | tr '\t' ' ')" "/mnt/usb/f: data|closed|true"

# luci-app-rtorrent common.lua wget(url): the URL (typed on the Add Torrent
# page, or an RSS feed) must reach wget as one argument, not as shell code.
new_case rtorrent-wget
{
	echo "COOKIES_FILE = '$WORK/cookies.txt'"
	extract luci/applications/luci-app-rtorrent/luasrc/model/cbi/rtorrent/common.lua '^local function shell_quote[(]' '^end'
	extract luci/applications/luci-app-rtorrent/luasrc/model/cbi/rtorrent/common.lua '^function wget[(]url[)]' '^end' |
		sed 's#/usr/bin/wget#wget#'
	echo "io.write(wget(\"http://192.0.2.5/a.torrent?x=1&y=2;echo injected > $WORK/injected\"))"
} > "$WORK/rt.lua"
lua_run "$WORK/rt.lua"
ok "URL run as shell code" "$(cat "$WORK/injected" 2> /dev/null && echo injected)" ""
ok "URL as one wget argument" "$(grep -c "^wget .*--output-document=- -- http://192.0.2.5/a.torrent?x=1&y=2;echo injected > $WORK/injected\$" "$WORK/log")" 1
ok "wget output returned" "$(cat "$WORK/out")" '{"ok":true}'

# the same wget through the installed module: common.lua runs under
# module() without package.seeall, so every global it calls must be one
# of its locals
new_case rtorrent-common-module
{
	echo 'for _, m in ipairs({"socket.http", "ssl.https", "ssl", "ltn12", "nixio.fs", "luci.dispatcher", "luci.model.cbi.rtorrent.string"}) do package.preload[m] = function() return {} end end'
	echo "package.preload['luci.model.cbi.rtorrent.common'] = assert(loadfile('$TOP/luci/applications/luci-app-rtorrent/luasrc/model/cbi/rtorrent/common.lua'))"
	echo 'local popen = io.popen; io.popen = function(c, m) return popen((c:gsub("^/usr/bin/wget ", "wget ")), m) end'
	echo 'local common = require "luci.model.cbi.rtorrent.common"'
	echo 'local ok, res = pcall(common.wget, "http://192.0.2.5/b.torrent")'
	echo 'io.write(tostring(ok), " ", tostring(res))'
	echo 'common.wget("--output-document=x")'
} > "$WORK/rtm.lua"
lua_run "$WORK/rtm.lua"
ok "wget through the module" "$(cat "$WORK/out")|$(grep -c '^wget .*--output-document=- -- http://192.0.2.5/b.torrent$' "$WORK/log")" 'true {"ok":true}|1'
# a link from an RSS feed that starts with "-" is a URL, not a wget option
ok "URL read as an option" "$(grep -c '^wget .*--output-document=- -- --output-document=x$' "$WORK/log")" 1

# common.human_time (ETA, tracker times) formats a duration; it read the
# seconds as a local time of day (os.date "*t"), right only one hour east
# of UTC (in UTC 1h 30m showed as "30m 0s"), and failed on an endless ETA
new_case rtorrent-human-time
RTC="$TOP/luci/applications/luci-app-rtorrent/luasrc/model/cbi/rtorrent"
{
	echo 'for _, m in ipairs({"socket.http", "ssl.https", "ssl", "ltn12", "nixio.fs", "luci.dispatcher"}) do package.preload[m] = function() return {} end end'
	echo "package.preload['luci.model.cbi.rtorrent.string'] = assert(loadfile('$RTC/string.lua'))"
	echo "package.preload['luci.model.cbi.rtorrent.common'] = assert(loadfile('$RTC/common.lua'))"
	echo 'local common = require "luci.model.cbi.rtorrent.common"'
	echo 'for _, s in ipairs({ 5, 61, 5400, 7322.5, 90061, 25 * 86400, 1 / 0, 0 / 0 }) do io.write(common.human_time(s), "|") end'
} > "$WORK/rth.lua"
lua_run "$WORK/rth.lua"
ok "durations" "$(cat "$WORK/out")" "5s|1m 1s|1h<br />30m 0s|2h<br />2m 2s|1d<br />1h 1m|&#8734;|&#8734;|&#8734;|"

# common.get_cookies sends the cookies of /etc/cookies.txt whose domain
# and path start the URL: as text (they were a Lua pattern, so a "-" in
# a domain never matched and a "." matched any character)
new_case rtorrent-cookies
{
	echo 'for _, m in ipairs({"socket.http", "ssl.https", "ssl", "ltn12", "luci.dispatcher"}) do package.preload[m] = function() return {} end end'
	echo 'package.preload["nixio.fs"] = function() return { readfile = function() return "# cookies\nmy-tracker.example.com\tFALSE\t/\tFALSE\t4000000000\ta\t1\n   \n  # indented comment\n.example.org\tTRUE\t/x\tTRUE\t4000000000\tb\t2\nempty.example.net\tFALSE\t/\tFALSE\t4000000000\tc\t\n" end } end'
	echo "package.preload['luci.model.cbi.rtorrent.string'] = assert(loadfile('$RTC/string.lua'))"
	echo "package.preload['luci.model.cbi.rtorrent.common'] = assert(loadfile('$RTC/common.lua'))"
	echo 'local common = require "luci.model.cbi.rtorrent.common"'
	echo 'for _, u in ipairs({ "http://my-tracker.example.com/announce", "https://t.example.org/x/a", "https://t.exampleXorg/x/a", "http://t.example.org/x/a", "http://empty.example.net/" }) do io.write(common.get_cookies(u), "|") end'
} > "$WORK/rtk.lua"
lua_run "$WORK/rtk.lua"
# a blank line, an indented comment and a cookie with an empty value are
# read without a Lua error (it failed every Add torrent by URL and RSS)
ok "cookies by domain and path" "$(cat "$WORK/out")" "a=1|b=2|||c=|"

# luci-app-rtorrent pages: torrent and file names come from the .torrent
# (or the swarm, for magnet links) and go into raw HTML: the name column
# and the page title; both escaped
new_case rtorrent-names-html
RTP="$TOP/luci/applications/luci-app-rtorrent/luasrc/model/cbi/rtorrent"
for p in main torrent/files torrent/info torrent/trackers torrent/peers; do
	h=AB12
	[ $p = main ] && h=
	"$LUA" "$TOP/tests/lib/rtorrent-pages.lua" "$RTP/$p.lua" "$RTP/common.lua" $h 2>&1 | sed "s#^#$p #"
done > "$WORK/out"
ok "unescaped names" "$(grep -c '<img src=x' "$WORK/out")" 0
ok "escaped names" "$(grep -c '&#60;img src=x onerror=alert(1)&#62;&#38;' "$WORK/out")" 7

# the download links carry the path as base64 in one request path
# segment, and the dispatcher splits the path on "/": a path whose base64
# held "/" reached the download as a cut, different path. The links come
# from the shipped files page (real base64), split as the dispatcher does,
# and go to the shipped controller; "+" and "/" travel as "-" and "_".
new_case rtorrent-download-links
P='/mnt/usb/ab?ab>x'
"$LUA" "$TOP/tests/lib/rtorrent-pages.lua" "$RTP/torrent/files.lua" "$RTP/common.lua" AB12 "$P" > "$WORK/links" 2>&1
{
	echo 'local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"'
	echo 'local function b64decode(s) s = s:gsub("[^%w+/=]", "") return (s:gsub(".", function(x) if x == "=" then return "" end local r, f = "", B64:find(x, 1, true) - 1 for i = 6, 1, -1 do r = r .. (f % 2 ^ i - f % 2 ^ (i - 1) > 0 and "1" or "0") end return r end):gsub("%d%d%d?%d?%d?%d?%d?%d?", function(x) if #x ~= 8 then return "" end local c = 0 for i = 1, 8 do c = c + (x:sub(i, i) == "1" and 2 ^ (8 - i) or 0) end return string.char(c) end)) end'
	echo 'package.preload["nixio"] = function() return { bin = { b64decode = b64decode } } end'
	echo 'package.preload["luci.model.cbi.rtorrent.download"] = function() return { download_file = function(p) print("file " .. p) end, download_all = function(p) print("all " .. p) end } end'
	echo "package.preload['luci.controller.rtorrent'] = assert(loadfile('$TOP/luci/applications/luci-app-rtorrent/luasrc/controller/rtorrent.lua'))"
	echo 'luci = { dispatcher = { context = {} } }'
	echo 'local c = require "luci.controller.rtorrent"'
	echo 'local function split(u) local t = {} for seg in u:gsub("^/cgi%-bin/luci/", ""):gmatch("[^/]+") do t[#t + 1] = seg end return t end'
	echo "for l in io.lines('$WORK/links') do"
	echo '	local u = l:match("href=\"(/cgi%-bin/luci/admin/rtorrent/download/[^\"]*)\"") if u then luci.dispatcher.context.requestpath = split(u) c.download() end'
	echo '	u = l:match("^redirect (.*)") if u then luci.dispatcher.context.requestpath = split(u) c.downloadall() end'
	echo 'end'
	# a link in the old form (plain base64) with neither "+" nor "/"
	echo 'luci.dispatcher.context.requestpath = { "admin", "rtorrent", "download", "L21udC91c2IvYS5ta3Y=" } c.download()'
} > "$WORK/rtl.lua"
lua_run "$WORK/rtl.lua"
ok "file and directory paths through the links" "$(tr '\n' '|' < "$WORK/out")" "file $P|all $P|file /mnt/usb/a.mkv|"

# main.lua filter: the torrent list of a tag page holds the torrents with
# that tag; the tag (from the URL) was a Lua pattern, so a tag with "-"
# listed nothing and one with "%" failed the page
new_case rtorrent-tag-filter
{
	extract luci/applications/luci-app-rtorrent/luasrc/model/cbi/rtorrent/main.lua '^function filter[(]' '^end'
	echo 'local l = { { name = "a", custom1 = "tv-shows", complete = 1 }, { name = "b", custom1 = "tvshows 100%", complete = 1 }, { name = "c", custom1 = "all", complete = 0 } }'
	echo 'for _, p in ipairs({ "tv-shows", "100%", "incomplete" }) do local ok, r = pcall(filter, l, p) local n = {} for _, d in ipairs(ok and r or {}) do n[#n + 1] = d.name end io.write(p, "=", table.concat(n, ","), "|") end'
} > "$WORK/rtf.lua"
lua_run "$WORK/rtf.lua"
ok "torrents of a tag page" "$(cat "$WORK/out")" "tv-shows=a|100%=b|incomplete=c|"

# main.lua Start/Stop/Remove act on the ticked torrents. The list is
# fetched again on submit and a ticked row was taken by its index there:
# a torrent added meanwhile (sorted before) made Stop or Remove act on
# its neighbour. The checkbox now posts the hash of its row: the shipped
# page renders list 1 (what the browser posts is select:rowvalue, as
# rtorrent/fvalue renders it, else "1"), then runs with list 2 and calls
# select.write for each row as Table.parse does, then the buttons.
new_case rtorrent-select-hash
cat > "$WORK/rts-pre.lua" << 'END'
local list = os.getenv("LIST")
local function row(h, n) return { hash = h, name = n, size_bytes = 1, bytes_done = 1, hashing = 0, state = 1, complete = 1, peers_accounted = 0, peers_complete = 0, down_rate = 0, up_rate = 0, ratio = 0, up_total = 0, timestamp_started = 0, timestamp_finished = 0, custom1 = "", custom2 = "x.png" } end
package.preload["rtorrent"] = function() return {
	multicall = function() if list == "1" then return { row("AAAA", "alpha"), row("BBBB", "beta") } end return { row("CCCC", "aaa"), row("AAAA", "alpha"), row("BBBB", "beta") } end,
	call = function(m, h) print("call " .. m .. " " .. tostring(h)) end } end
luci.http = { redirect = function() end }
function after()
	if list == "1" then
		for i = 1, 2 do print("post " .. i .. " " .. (select.rowvalue and select:rowvalue(i) or "1")) end
		return
	end
	local posted = { [2] = os.getenv("POSTED") }
	select.formvalue = function(self, i) return posted[i] end
	for i = 1, 3 do if posted[i] then select.write(select, i, "1") end end
	stop.write(stop, "x")
	remove.write(remove, "x")
end
END
LIST=1 "$LUA" "$TOP/tests/lib/rtorrent-pages.lua" "$RTP/main.lua" "$RTP/common.lua" all "" "$WORK/rts-pre.lua" > "$WORK/rts1" 2>&1
# beta (index 2) ticked on the page of list 1
POSTED=$(sed -n 's/^post 2 //p' "$WORK/rts1")
LIST=2 POSTED=$POSTED "$LUA" "$TOP/tests/lib/rtorrent-pages.lua" "$RTP/main.lua" "$RTP/common.lua" all "" "$WORK/rts-pre.lua" > "$WORK/rts2" 2>&1
ok "Stop and Remove act on the ticked torrent" "$(grep '^call ' "$WORK/rts2" | tr '\n' '|')" "call d.stop BBBB|call d.close BBBB|call d.close BBBB|call d.erase BBBB|"
# a page loaded before the update posts "1"
LIST=2 POSTED=1 "$LUA" "$TOP/tests/lib/rtorrent-pages.lua" "$RTP/main.lua" "$RTP/common.lua" all "" "$WORK/rts-pre.lua" > "$WORK/rts3" 2>&1
ok "posted 1" "$(grep -c '^call ' "$WORK/rts3")" 0
ok "checkbox value in rtorrent/fvalue" "$(grep -c 'attr("value", self.rowvalue and self:rowvalue(section) or self.enabled or 1)' "$TOP/luci/applications/luci-app-rtorrent/luasrc/view/rtorrent/fvalue.htm")" 1

# luci-app-rtorrent xmlrpc: string parameters (download directory, tags,
# RSS rule values) are XML text; "&" and "<" must be escaped or the
# request is not well-formed and rtorrent rejects it
new_case rtorrent-xmlrpc-string
{
	echo 'package.preload["lxp"] = function() return {} end'
	echo 'package.preload["lxp.lom"] = function() return { parse = function() end } end'
	echo "package.preload['xmlrpc'] = assert(loadfile('$TOP/luci/applications/luci-app-rtorrent/root/usr/lib/lua/xmlrpc/init.lua'))"
	echo 'io.write(require("xmlrpc").clEncode("d.directory.set", "/mnt/TV & Films <1>"))'
} > "$WORK/xr.lua"
lua_run "$WORK/xr.lua"
ok "string parameter" "$(grep -o '<string>.*</string>' "$WORK/out")" '<string>/mnt/TV &amp; Films &lt;1&gt;</string>'

# get(url) follows a 301 to the Location the server sends (an RSS feed
# host, a tracker favicon host): a bounded number of times, and only to
# a Location that is there
new_case rtorrent-get-redirect
RTC="$TOP/luci/applications/luci-app-rtorrent/luasrc/model/cbi/rtorrent"
{
	echo 'local calls = 0'
	echo 'local http = { request = function(r) calls = calls + 1; if calls > 50 then error("redirect loop") end; return 1, 301, { location = not r.url:find("nolocation") and r.url or nil }, "HTTP/1.1 301 Moved" end }'
	echo 'for _, m in ipairs({"ssl", "ltn12", "nixio.fs", "luci.dispatcher"}) do package.preload[m] = function() return { sink = { table = function() end } } end end'
	echo 'package.preload["socket.http"] = function() return http end'
	echo 'package.preload["ssl.https"] = function() return http end'
	echo "package.preload['luci.model.cbi.rtorrent.string'] = assert(loadfile('$RTC/string.lua'))"
	echo "package.preload['luci.model.cbi.rtorrent.common'] = assert(loadfile('$RTC/common.lua'))"
	echo 'local common = require "luci.model.cbi.rtorrent.common"'
	echo 'common.get_cookies = function() return "" end'
	echo 'local ok, res, st = pcall(common.get, "http://192.0.2.7/loop")'
	echo 'print("loop", ok, res, st, calls)'
	echo 'calls = 0'
	echo 'ok, res, st = pcall(common.get, "http://192.0.2.7/nolocation")'
	echo 'print("nolocation", ok, res, st, calls)'
} > "$WORK/redir.lua"
lua_run "$WORK/redir.lua"
ok "redirect loop" "$(grep '^loop' "$WORK/out" | tr '\t' ' ')" "loop true false HTTP/1.1 301 Moved 6"
ok "redirect without a Location" "$(grep '^nolocation' "$WORK/out" | tr '\t' ' ')" "nolocation true false HTTP/1.1 301 Moved 1"

# luci-app-rtorrent rss_downloader.lua (run by rtorrent every 300 s): every
# module it requires exists under the name current LuCI ships (the date
# helpers are luci.http.date in luci-lib-httpprotoutils); with no feed it
# runs to the end. Modules of the package load from the tree; LuCI, nixio,
# socket and lxp are stubs.
new_case rtorrent-rss-requires
RTL=$TOP/luci/applications/luci-app-rtorrent
{
	echo "package.path = '$RTL/root/usr/lib/lua/?.lua;$RTL/root/usr/lib/lua/?/init.lua;' .. package.path"
	echo 'for _, m in ipairs({"socket", "socket.unix", "socket.http", "ssl.https", "ssl", "ltn12", "lxp", "lxp.lom", "nixio", "nixio.fs", "luci.dispatcher"}) do package.preload[m] = function() return {} end end'
	echo 'package.preload["luci.model.uci"] = function() return { cursor = function() return { foreach = function() end, get = function() end } end } end'
	echo 'package.preload["luci.http.date"] = function() return { to_unix = function() return 0 end } end'
	echo "package.preload['luci.model.cbi.rtorrent.common'] = assert(loadfile('$RTL/luasrc/model/cbi/rtorrent/common.lua'))"
	echo "package.preload['luci.model.cbi.rtorrent.string'] = assert(loadfile('$RTL/luasrc/model/cbi/rtorrent/string.lua'))"
	echo "dofile('$RTL/root/usr/lib/lua/rss_downloader.lua')"
	echo 'io.write("end")'
} > "$WORK/rss.lua"
lua_run "$WORK/rss.lua"
ok "rss_downloader runs to the end" "$(cat "$WORK/out")$(sed -n 's/.*module .\([^ ]*\). not found.*/missing \1/p' "$WORK/err")" "end"
ok "luci-lib-httpprotoutils dependency" "$(grep -c '^LUCI_DEPENDS.*+luci-lib-httpprotoutils' "$RTL/Makefile")" 1

# rss_downloader.lua adds the new items of a feed that match a rule. An
# item without a date or a title stopped the run (the items after it were
# never added), and the stored last date was the first item's, written
# before the items, not the newest one. The shipped script runs with a
# feed whose items are: dated 100, no date, dated 400 without a link,
# dated 300, dated 200 without a title, and a date that does not parse
# (to_unix answers nil).
new_case rtorrent-rss-items
{
	echo "package.path = '$RTL/root/usr/lib/lua/?.lua;$RTL/root/usr/lib/lua/?/init.lua;' .. package.path"
	echo 'for _, m in ipairs({"socket", "socket.unix", "socket.http", "ssl.https", "ssl", "ltn12", "lxp", "nixio.fs", "luci.dispatcher"}) do package.preload[m] = function() return {} end end'
	echo 'local function it(d, t) local x = { tag = "item" } if d then x[#x + 1] = { tag = "pubDate", d } end if t then x[#x + 1] = { tag = "title", t } end x[#x + 1] = { tag = "link", "http://198.51.100.7/" .. (t or "x") } return x end'
	echo 'local nolink = { tag = "item", { tag = "pubDate", "400" }, { tag = "title", "Show E" } }'
	echo 'local rss = { tag = "rss", { tag = "channel", it("100", "Show A"), it(nil, "Show B"), nolink, it("300", "Show C"), it("200", nil), it("Sun, 32 Foo", "Show D") } }'
	echo 'package.preload["lxp.lom"] = function() return { parse = function() return rss end } end'
	echo 'package.preload["luci.model.uci"] = function() return { cursor = function() return {'
	echo '	foreach = function(self, c, t, f) if t == "rss-feed" then f({ [".name"] = "feed1", name = "f", url = "http://198.51.100.7/rss", enabled = "1", lastupdate = "50" }) else f({ name = "r", feed = "f", match = "show", destdir = "/mnt/usb", enabled = "1" }) end end,'
	echo '	get = function() end, set = function(self, c, s, o, v) print("set " .. o .. " " .. v) end, save = function() end, commit = function() end } end } end'
	echo 'package.preload["luci.http.date"] = function() return { to_unix = function(s) return tonumber(s) end } end'
	echo 'package.preload["bencode"] = function() return { decode = function() return { info = { ["piece length"] = 1048576, pieces = ("x"):rep(20) } } end } end'
	echo 'package.preload["rtorrent"] = function() return { call = function(...) local p = { ... } print("add " .. p[#p]) end } end'
	echo 'package.preload["nixio"] = function() return { bin = { b64encode = function(s) return s end } } end'
	echo "package.preload['luci.model.cbi.rtorrent.string'] = assert(loadfile('$RTL/luasrc/model/cbi/rtorrent/string.lua'))"
	echo "local common = assert(loadfile('$RTL/luasrc/model/cbi/rtorrent/common.lua'))"
	echo 'package.preload["luci.model.cbi.rtorrent.common"] = function() local m = common() package.loaded["luci.model.cbi.rtorrent.common"].get = function() return true, "torrent" end return package.loaded["luci.model.cbi.rtorrent.common"] end'
	echo "local ok, e = pcall(dofile, '$RTL/root/usr/lib/lua/rss_downloader.lua') if not ok then print('error') end"
} > "$WORK/rssi.lua"
lua_run "$WORK/rssi.lua"
ok "items added and the stored date" "$(grep -e '^add ' -e '^set ' -e '^error' "$WORK/out" | tr '\n' '|')" "add d.custom3.set=http://198.51.100.7/Show A|add d.custom3.set=http://198.51.100.7/Show C|set lastupdate 400|"

# luci-app-rtorrent values that may be missing: "Download all" without a
# User-Agent header (string.lower(nil)), the done percent of a torrent of
# size 0 (a magnet link before its metadata: nan) and an RSS link whose
# answer decodes without an info dictionary (indexing nil ended the run)
new_case rtorrent-missing-values
{
	echo 'nixio = { fs = { realpath = function(p) return p end } }'
	echo 'http = { getenv = function() return nil end }'
	echo 'function security_check() return true end'
	echo 'function download_all_as_tar() print("tar") end'
	echo 'function download_all_as_zip() print("zip") end'
	extract luci/applications/luci-app-rtorrent/luasrc/model/cbi/rtorrent/download.lua '^function download_all[(]' '^end'
	echo 'print(pcall(download_all, "/mnt/x"))'
	echo 'string.ends = function(s, e) return e == "" or s:sub(-#e) == e end'
	echo 'function status() return "down" end; function eta() return 0 end; function favicon() return "" end'
	extract luci/applications/luci-app-rtorrent/luasrc/model/cbi/rtorrent/main.lua '^function add_custom[(]' '^end'
	echo 'local d = { custom1 = "", custom2 = "", hash = "h", bytes_done = 0, size_bytes = 0 }; add_custom({ d })'
	echo 'print("percent " .. string.format("%.1f%%", d.done_percent))'
	echo 'bencode = { decode = function(s) if s == "noinfo" then return { failure = "x" } end return 7 end }'
	echo 'function log(m) print("log") end'
	extract luci/applications/luci-app-rtorrent/root/usr/lib/lua/rss_downloader.lua '^function get_torrent_size[(]' '^end'
	echo 'print("size", pcall(get_torrent_size, "noinfo")); print("size", pcall(get_torrent_size, "i7e"))'
} > "$WORK/rtmiss.lua"
lua_run "$WORK/rtmiss.lua"
ok "no User-Agent|size 0|no info|not a dict" "$(grep -v '^log$' "$WORK/out" | tr '\t' ' ' | tr '\n' '|')" "zip|true|percent 0.0%|size true nil|size true nil|"
ok "torrents without info logged" "$(grep -c '^log$' "$WORK/out")" 2
# xmlrpc.scgi call: the socket of each call is closed, on an answer, on
# an error status and on an answer without a status (a Lua error)
new_case rtorrent-scgi-close
{
	echo 'local closed, answers = 0'
	echo 'local function sock() local lines = table.remove(answers, 1) return { send = function() end, close = function() closed = closed + 1 end, receive = function(self, n) return table.remove(lines, 1) end, connect = function() return 1 end } end'
	echo 'package.preload["socket"] = function() return { connect = function() return sock() end, skip = function(d, ...) return select(d + 1, ...) end } end'
	echo 'package.preload["socket.unix"] = function() return { stream = function() return sock() end } end'
	echo 'package.preload["xmlrpc"] = function() return { clEncode = function() return "x" end, clDecode = function(b) return true, b end } end'
	echo "package.preload['xmlrpc.scgi'] = assert(loadfile('$RTL/root/usr/lib/lua/xmlrpc/scgi.lua'))"
	echo 'local scgi = require "xmlrpc.scgi"'
	echo 'answers = { { "Status: 200 OK", "Content-Length: 2", "", "ok" }, { "Status: 500 Error", "", "" }, { "Content-Length: 2", "", "ok" } }'
	echo 'for _, a in ipairs({ "/var/run/rtorrent.sock", "localhost", "/var/run/rtorrent.sock" }) do local r = { pcall(scgi.call, a, 5000, "m") } io.write(tostring(r[1]), " ", r[1] and r[3] or "-", " ", closed, "|") end'
} > "$WORK/scgi.lua"
lua_run "$WORK/scgi.lua"
ok "sockets closed" "$(cat "$WORK/out")" "true ok 1|false - 2|false - 3|"

# deepbot validate_utf8: only the bytes that never occur in UTF-8 (0xC0,
# 0xC1, 0xF5-0xFF) become "?"; Cyrillic and accented text stays as it is
new_case deepbot-validate-utf8
{
	extract packages/net/deepbot/files/usr/bin/deepbot.lua '^local function validate_utf8[(]' '^end'
	printf '%s\n' 'io.write(validate_utf8("Привет, ёжик café"), "|", validate_utf8("a\192b\193c\245d\255e"), "|")'
} > "$WORK/u8.lua"
lua_run "$WORK/u8.lua"
ok "UTF-8 text" "$(cat "$WORK/out")" "Привет, ёжик café|a?b?c?d?e|"

# deepbot curl_post: token (URL) and API key (header) not on the curl
# command line, values with quotes stay data, temp files removed.
new_case deepbot-curl-post
{
	echo "local PROXY_URL = \"http://user:pa'ss;echo injected > $WORK/injected;'@192.0.2.6:3128\""
	echo 'local function dbg(m) io.stderr:write(m, "\n") end'
	echo 'local function err(m) io.stderr:write(m, "\n") end'
	# os.tmpname is /tmp/lua_XXXXXX in lua 5.1; the test keeps it in $WORK
	echo "local tmpn = 0"
	echo "os.tmpname = function() tmpn = tmpn + 1; local p = '$WORK/luatmp/t' .. tmpn; io.open(p, 'w'):close(); return p end"
	extract packages/net/deepbot/files/usr/bin/deepbot.lua '^local function curl_cfg_str[(]' '^end'
	extract packages/net/deepbot/files/usr/bin/deepbot.lua '^local function curl_post[(]' '^end' | sed "s#/tmp/#$WORK/luatmp/#g"
	echo 'io.write(curl_post("https://api.telegram.org/bot123456:example-token/sendMessage",'
	echo '  { ["Authorization"] = "Bearer example-key", ["Content-Type"] = "application/json" }, "{\"text\":\"hi\"}") or "nil")'
} > "$WORK/db.lua"
lua_run "$WORK/db.lua"
ok "value run as shell code" "$(cat "$WORK/injected" 2> /dev/null && echo injected)" ""
ok "secrets on the curl command line" "$(grep '^curl ' "$WORK/log" | grep -c -e example-token -e example-key)" 0
ok "secrets in the debug log" "$(grep -c -e example-token -e example-key "$WORK/err")" 0
ok "URL, headers and proxy in the curl config" "$(grep '^config ' "$WORK/log" | sort | tr '\n' '|')" \
	"config header = \"Authorization: Bearer example-key\"|config header = \"Content-Type: application/json\"|config proxy = \"http://user:pa'ss;echo injected > $WORK/injected;'@192.0.2.6:3128\"|config url = \"https://api.telegram.org/bot123456:example-token/sendMessage\"|"
ok "body sent" "$(grep '^body ' "$WORK/log")" 'body {"text":"hi"}'
ok "response returned" "$(cat "$WORK/out")" '{"ok":true}'
ok "temp files left" "$(ls -A "$WORK/luatmp" | grep -c .)" 0

# deepbot: curl gets a transfer time that fits the call. The getUpdates
# long poll (timeout 30) had -m 30 and was cut at the moment Telegram
# answered; AI answers taking more than 30 s were lost.
new_case deepbot-curl-max-time
{
	echo 'local PROXY_URL = ""'
	echo 'local function dbg() end'
	echo 'local function err(m) io.stderr:write(m, "\n") end'
	echo "os.tmpname = function() local p = '$WORK/luatmp/t' .. math.random(1e9); io.open(p, 'w'):close(); return p end"
	extract packages/net/deepbot/files/usr/bin/deepbot.lua '^local function curl_cfg_str[(]' '^end'
	extract packages/net/deepbot/files/usr/bin/deepbot.lua '^local function curl_post[(]' '^end'
	echo 'local TG_API_BASE = "https://api.telegram.org/botX"'
	# a body that ends with a newline keeps the stub log one line per call
	echo 'local json = { encode = function() return "{}\n" end, decode = function() return { ok = true } end }'
	extract packages/net/deepbot/files/usr/bin/deepbot.lua '^local function tg_call[(]' '^end'
	echo 'tg_call("getUpdates", { offset = 0, timeout = 30 }, true)'
	echo 'tg_call("sendMessage", { chat_id = 1, text = "x" }, true)'
} > "$WORK/dbm.lua"
lua_run "$WORK/dbm.lua"
ok "curl -m of the long poll and of a send" "$(grep '^curl ' "$WORK/log" | sed 's/^curl -s -m \([0-9]*\) .*/\1/' | tr '\n' ' ')" "45 30 "
ok "AI call -m" "$(grep -c '^    }, payload, 180)$' "$TOP/packages/net/deepbot/files/usr/bin/deepbot.lua")" 1

# deepbot: the startup line shows the proxy without its user:password
new_case deepbot-proxy-log
{
	echo 'local function info(m) io.write(m, "|") end'
	for u in 'http://user:example-pass@192.0.2.6:3128' 'socks5h://us/er:p@ss@192.0.2.6:1080' 'user:pw@192.0.2.6:8080' 'http://192.0.2.6:3128' ''; do
		echo "local PROXY_URL = \"$u\""
		echo 'do'
		awk '/^    info\("Proxy: "/ { on = 1 } on { print } on && /\)\)$/ { exit }' "$TOP/packages/net/deepbot/files/usr/bin/deepbot.lua"
		echo 'end'
	done
} > "$WORK/dbp.lua"
lua_run "$WORK/dbp.lua"
ok "proxy line" "$(cat "$WORK/out")" "Proxy: http://***@192.0.2.6:3128|Proxy: socks5h://***@192.0.2.6:1080|Proxy: ***@192.0.2.6:8080|Proxy: http://192.0.2.6:3128|Proxy: none|"

# deepbot: the context sent to the API is the newest stored rows, oldest
# first, and holds the user's questions (only the answers were saved, and
# ORDER BY timestamp ASC LIMIT 10 sent the first ten rows for ever)
new_case deepbot-history
{
	echo 'local sql'
	echo 'local db = { prepare = function(self, q) sql = q; return { bind_values = function() end, nrows = function() return function() end end, finalize = function() end } end }'
	extract packages/net/deepbot/files/usr/bin/deepbot.lua '^local function get_user_messages[(]' '^end'
	echo 'get_user_messages(7, 3); io.write(sql)'
} > "$WORK/dbh.lua"
lua_run "$WORK/dbh.lua"
SQLITE=$(command -v sqlite3 || true)
if [ -n "$SQLITE" ]; then
	sed -e 's/?/7/' -e 's/?/3/' "$WORK/out" > "$WORK/dbh.sql"
	{
		echo 'CREATE TABLE conversations (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, role TEXT NOT NULL, content TEXT NOT NULL, timestamp DATETIME DEFAULT CURRENT_TIMESTAMP, tokens INTEGER DEFAULT 0);'
		for i in 1 2 3 4 5 6; do echo "INSERT INTO conversations (user_id, role, content, timestamp) VALUES (7, 'user', 'm$i', '2026-01-01 00:00:00');"; done
		echo "INSERT INTO conversations (user_id, role, content) VALUES (8, 'user', 'other');"
		cat "$WORK/dbh.sql"; echo ';'
	} | "$SQLITE" > "$WORK/dbh.out"
	ok "newest rows, oldest first" "$(cut -d'|' -f2 "$WORK/dbh.out" | tr '\n' ' ')" "m4 m5 m6 "
else
	echo "SKIP deepbot-history SQL part: no sqlite3"
fi
{
	echo 'local saved = {}'
	echo 'local function save_message(u, role, c) saved[#saved + 1] = role .. "=" .. c end'
	echo 'local function info() end local function err() end'
	echo 'local function get_daily_token_usage() return 0 end local function get_user_limit() return 1e6 end local function estimate_tokens() return 1 end'
	echo 'local function get_user_messages() return { { role = "system", content = "s" } } end'
	echo 'local AI_MODEL, DEEPSEEK_API_URL, DEEPSEEK_API_KEY = "m", "u", "k"'
	echo 'local json = { encode = function() return "{}" end, decode = function() return { choices = { { message = { content = "answer" } } }, usage = {} } end }'
	echo 'local function curl_post() return "{}" end'
	extract packages/net/deepbot/files/usr/bin/deepbot.lua '^local function call_deepseek[(]' '^end'
	echo 'call_deepseek(7, "question"); io.write(table.concat(saved, " "))'
} > "$WORK/dbq.lua"
lua_run "$WORK/dbq.lua"
ok "question and answer saved" "$(cat "$WORK/out")" "user=question assistant=answer"
# the system prompt opens every request and is never stored: with no
# history it was stored once and fell out of the newest 10 rows later;
# a system row stored by an older version is not sent twice
dbq_roles() { # HISTORY (Lua table of rows)
	sed -e "s/^local function get_user_messages() .*/local function get_user_messages() return $1 end/" \
		-e 's/^local json = { encode = function() return "{}" end,/local json = { encode = function(t) for _, m in ipairs(t.messages) do sent[#sent + 1] = m.role end return "{}" end,/' \
		-e '1i local sent = {}' -e 's/^call_deepseek(7, "question"); .*/call_deepseek(7, "question"); io.write(table.concat(sent, ","), "|", table.concat(saved, " "))/' "$WORK/dbq.lua" > "$WORK/dbq2.lua"
	lua_run "$WORK/dbq2.lua"
	cat "$WORK/out"
}
ok "no history: sent|saved" "$(dbq_roles '{}')" "system,user|user=question assistant=answer"
ok "system row out of the window: sent" "$(dbq_roles '{ { role = "user", content = "q" }, { role = "assistant", content = "a" } }')" "system,user,assistant,user|user=question assistant=answer"
ok "old system row and an exchange: sent|saved" "$(dbq_roles '{ { role = "system", content = "s" }, { role = "user", content = "q" }, { role = "assistant", content = "a" } }')" "system,user,assistant,user|user=question assistant=answer"
# deepbot long poll: an answer that is not ok (Telegram answers a bad
# token or a second poller at once) waits before the next poll, as no
# answer does; the loop spun without a pause. The loop is the shipped one.
{
	echo 'local polls = 0'
	echo 'local function dbg() end local function info() end local function err() end local function dispatch() end'
	echo 'local function tg_call() polls = polls + 1 if polls > 3 then error("stop") end if polls == 1 then return nil end return { ok = false } end'
	echo 'local socket = { sleep = function(n) io.write("sleep ", n, "|") end }'
	echo 'pcall(function()'
	extract packages/net/deepbot/files/usr/bin/deepbot.lua '^    local offset = 0' '^    end$'
	echo 'end)'
} > "$WORK/dbl.lua"
lua_run "$WORK/dbl.lua"
ok "pause after no answer and after answers not ok" "$(cat "$WORK/out")" "sleep 5|sleep 5|sleep 5|"

# deepbot cuts long texts (an answer over 4000 bytes, a /history line
# over 200) at a character boundary: a byte cut left half a Cyrillic
# letter before the "…", which Telegram rejects as invalid UTF-8
{
	echo 'local function split(t) return t:find("\208\226", 1, true) and "split" or "whole" end'
	extract packages/net/deepbot/files/usr/bin/deepbot.lua '^local function utf8_cut[(]' '^end'
	extract packages/net/deepbot/files/usr/bin/deepbot.lua '^local function sanitize_text[(]' '^end'
	echo 'local t = sanitize_text(("a"):rep(3999) .. ("\208\182"):rep(2)) io.write("answer ", split(t), " ", #t, "|")'
	echo 'local function get_history_messages() return { { role = "user", content = ("a"):rep(199) .. "\208\182x" } } end'
	echo 'local function send_message(c, text) io.write("history ", split(text), "|") end'
	extract packages/net/deepbot/files/usr/bin/deepbot.lua '^local function handle_history[(]' '^end'
	echo 'handle_history({ from = { id = 7 }, chat = { id = 7 } })'
} > "$WORK/dbu.lua"
lua_run "$WORK/dbu.lua"
ok "cut at a character boundary" "$(cat "$WORK/out")" "answer whole 4002|history whole|"

# deepbot in a group: the mention of the bot is cut from the message and
# the rest goes to the AI as written (it went lowercased)
{
	echo 'local GROUP_MENTION_ONLY, BOT_USERNAME = true, "Example_Bot"'
	echo 'local function dbg() end local function normalize_text(t) return t end'
	extract packages/net/deepbot/files/usr/bin/deepbot.lua '^local function group_filter[(]' '^end'
	echo 'local ok, t = group_filter({ chat = { type = "group" }, text = "@example_bot What Is DNS? Ask @EXAMPLE_BOT" }) io.write(tostring(ok), " ", t)'
} > "$WORK/dbg.lua"
lua_run "$WORK/dbg.lua"
ok "prompt after the mention" "$(cat "$WORK/out")" "true What Is DNS? Ask"

# deepbot counts the tokens of a UTC day, as /tokens says ("reset at
# midnight UTC") and the /limit list reads them (date('now')); the usage
# was written and read under the local date. os.date answers a marker per
# format, so the test does not depend on the clock or the time zone.
{
	echo 'os.date = function(f) return f == "!%Y-%m-%d" and "UTC-DAY" or "LOCAL-DAY" end'
	echo 'local days = {}'
	echo 'local db = { exec = function(self, q) days[#days + 1] = q:match("%d%d%d%d%-%d%d%-%d%d") or q:match("[A-Z]+%-DAY") end, prepare = function() return { bind_values = function(self, ...) local v = { ... } if type(v[2]) == "string" and v[2]:find("DAY") then days[#days + 1] = v[2] end end, step = function() end, nrows = function() return function() end end, finalize = function() end } end }'
	echo 'local function normalize_text(t) return t end'
	extract packages/net/deepbot/files/usr/bin/deepbot.lua '^local function save_message[(]' '^end'
	extract packages/net/deepbot/files/usr/bin/deepbot.lua '^local function get_daily_token_usage[(]' '^end'
	echo 'save_message(7, "assistant", "a", 5); get_daily_token_usage(7); io.write(table.concat(days, " "))'
} > "$WORK/dbd.lua"
lua_run "$WORK/dbd.lua"
ok "usage days written and read" "$(cat "$WORK/out")" "UTC-DAY UTC-DAY UTC-DAY"
ok "/limit list day" "$(grep -c "tu.date = date('now')" "$TOP/packages/net/deepbot/files/usr/bin/deepbot.lua")" 1

# deepbot creates the directory of the configured database (it created
# /usr/share/deepbot only) with the path as one argument, and stops with a
# log line when the database does not open (it went on and failed on a
# nil db)
cat > "$WORK/bin7/mkdir" << 'END'
#!/bin/sh
printf 'mkdir %s' "$#" >> "$STUB_LOG"
for a in "$@"; do printf ' [%s]' "$a" >> "$STUB_LOG"; done
echo >> "$STUB_LOG"
END
chmod 755 "$WORK/bin7/mkdir"
{
	echo "local DATABASE_NAME = \"/srv/bot data/it's;echo injected > $WORK/injected;'/chat.db\""
	echo 'local db'
	echo 'local function info() end local function err(m) io.write("ERR ", m, "|") end'
	echo 'local sqlite3 = { OK = 0, open = function() return nil, 14, "unable to open database file" end }'
	echo 'os.exit = function(c) error("exit " .. c, 0) end'
	extract packages/net/deepbot/files/usr/bin/deepbot.lua '^local function init_database[(]' '^end'
	echo 'local ok, e = pcall(init_database) io.write(e)'
} > "$WORK/dbi.lua"
lua_run "$WORK/dbi.lua"
ok "database directory as one argument" "$(cat "$WORK/log")" "mkdir 2 [-p] [/srv/bot data/it's;echo injected > $WORK/injected;']"
ok "value run as shell code" "$(cat "$WORK/injected" 2> /dev/null)" ""
ok "database open failure" "$(cat "$WORK/out")" "ERR Cannot open the database /srv/bot data/it's;echo injected > $WORK/injected;'/chat.db: unable to open database file|exit 1"
rm -f "$WORK/bin7/mkdir"

# the same first message of an empty history is answered by the API
# again: an answer cache keyed by user and prompt served the old answer.
# The history functions and call_deepseek are the shipped ones; db is an
# in-memory table and the API a counter.
{
	echo 'local rows, api = {}, 0'
	echo 'local db = {}'
	echo 'function db:prepare() local st = {} function st:bind_values(...) st.v = { ... } end function st:step() rows[#rows + 1] = { u = st.v[1], role = st.v[2], content = st.v[3] } end function st:nrows() local mine = {} for _, r in ipairs(rows) do if r.u == st.v[1] then mine[#mine + 1] = r end end local i = math.max(#mine - st.v[2], 0) return function() i = i + 1 return mine[i] end end function st:finalize() end return st end'
	echo 'function db:exec(q) local u = q:match("^DELETE FROM conversations WHERE user_id=(%d+)$") if u then local keep = {} for _, r in ipairs(rows) do if r.u ~= tonumber(u) then keep[#keep + 1] = r end end rows = keep end end'
	echo 'local function normalize_text(t) return t end local function info() end local function err() end'
	echo 'local function get_daily_token_usage() return 0 end local function get_user_limit() return 1e6 end local function estimate_tokens() return 1 end'
	echo 'local AI_MODEL, DEEPSEEK_API_URL, DEEPSEEK_API_KEY = "m", "u", "k"'
	echo 'local json = { encode = function() return "{}" end, decode = function() return { choices = { { message = { content = "answer" .. api } } }, usage = {} } end }'
	echo 'local function curl_post() api = api + 1 return "{}" end'
	extract packages/net/deepbot/files/usr/bin/deepbot.lua '^local function get_user_messages[(]' '^end'
	extract packages/net/deepbot/files/usr/bin/deepbot.lua '^local function save_message[(]' '^end'
	extract packages/net/deepbot/files/usr/bin/deepbot.lua '^local function call_deepseek[(]' '^end'
	echo 'local function ask(u, p) local d = call_deepseek(u, p) return d.choices[1].message.content end'
	echo 'ask(7, "hello"); db:exec("DELETE FROM conversations WHERE user_id=7")'
	echo 'print("again", ask(7, "hello"), api)'
} > "$WORK/dbc.lua"
lua_run "$WORK/dbc.lua"
ok "same first message of an empty history: API answer" "$(grep '^again' "$WORK/out" | tr '\t' ' ')" "again answer2 2"
fi

# Config files that hold credentials are installed 0600 (INSTALL_CONF,
# rules.mk:396); their readers run as root.
new_case secret-config-modes
ok "3proxy.cfg (auth users and passwords)" "$(grep -c 'chmod 0600 $(1)/etc/3proxy.cfg$' "$TOP/packages/net/3proxy/Makefile")" 1

# 3proxy runs under procd, which tracks the started process and kills the
# instance cgroup when it exits (procd service/instance.c:1538-1543): the
# shipped config must not make 3proxy fork into the background ("daemon",
# 3proxy src/conf.c:443-444, common.c:86-97: the parent exits).
new_case 3proxy-procd
ok "daemon in the shipped 3proxy.cfg" "$(grep -c '^[[:space:]]*daemon' "$TOP/packages/net/3proxy/files/etc/3proxy.cfg")" 0

# 3proxy reports configuration errors on stderr; procd discards it unless
# the instance asks for it (procd service/instance.c:691-693)
ok "init forwards stderr to the log" "$(grep -c 'procd_set_param stderr 1' "$TOP/packages/net/3proxy/files/etc/init.d/3proxy")" 1

# procd stops the instance it started; "killall 3proxy" in stop_service
# also killed 3proxy processes the service did not start
ok "killall in the init" "$(grep -c killall "$TOP/packages/net/3proxy/files/etc/init.d/3proxy")" 0

# luci-app-rtorrent: rtorrent.conf runs the RSS downloader with
# execute2=/usr/lib/lua/rss_downloader.lua, so the file needs its exec
# bit (luci.mk copies root/ with modes kept)
new_case rtorrent-rss-exec
ok "rss_downloader.lua executable" "$([ -x "$TOP/luci/applications/luci-app-rtorrent/root/usr/lib/lua/rss_downloader.lua" ] && echo yes)|$(grep -c '^schedule = rss_downloader,300,300,"execute2=/usr/lib/lua/rss_downloader.lua"$' "$TOP/luci/applications/luci-app-rtorrent/root/etc/rtorrent.conf")" "yes|1"

# ndpi-netfilter 0002: the MurmurHash tail switch must fall through from
# case 3 to 2 to 1 (only case 1 mixes the tail into the hash); a break
# there makes keys that differ in their last 2-3 bytes hash the same
new_case ndpi-murmurhash-tail
P=packages/net/ndpi-netfilter/patches/0002-fix-build-murmurhash.patch
ok "tail switch" "$(awk '/^ *case [0-9]:/ { c = $2 } /^\+ *break;/ { printf "break-after-%s ", c } /^\+ *__attribute__\(\(__fallthrough__\)\);/ { printf "fall-after-%s ", c }' "$TOP/$P")" "fall-after-3: fall-after-2: break-after-1: "

# qminfo: NAS Get Signal Info gives 5G RSRP in dBm and RSRQ in dB (SNR
# in 0.1 dB); the nr_* fields are 0.1 units (as the cell location info
# fills them) and are divided by 10 on output
new_case qminfo-nr-signal-units
Q=packages/utils/qminfo/src/qminfo.c
fn_body "$TOP/$Q" on_signal_info > "$WORK/sig"
ok "NR RSRP/RSRQ stored" "$(grep -E '^ +info\.(nr_rsrp|nr_rsrq|rsrq) +=.*nr_rsr' "$WORK/sig" | tr -s ' ' | tr '\n' '|')" " info.nr_rsrp = nr_rsrp > -32700 ? nr_rsrp * 10 : nr_rsrp;| info.nr_rsrq = nr_rsrq > -32700 ? nr_rsrq * 10 : nr_rsrq;| info.rsrq = (gint8)nr_rsrq;|"

# qminfo JSON mode: a 5G SA cell whose system info set no nr_sa (only the
# serving system said "5G NR") is "5GNR" as well; "5G NR" matched neither
# ch_to_band nor the LuCI pages (no band, no NR rows)
new_case qminfo-json-mode
ok "5G NR of the serving system" "$(awk '/const char \*json_mode_str;/ { on = 1 } on && /json_mode_str = "5GNR";/ { print prev; exit } on { prev = $0 }' "$TOP/packages/utils/qminfo/src/qminfo.c" | tr -s ' ')" " else if (info.nr_sa || strcmp(info.mode, \"5G NR\") == 0)"

# qminfo on_model: the QMI model counts as known (without the USB
# manufacturer/product, e.g. a PCIe modem, on_manufacturer overwrote it)
new_case qminfo-qmi-model
fn_body "$TOP/packages/utils/qminfo/src/qminfo.c" on_model > "$WORK/model"
ok "QMI model kept" "$(awk '/get_model\(out, &v, NULL\) && v/ { on = 1 } on && /has_model = TRUE;/ { print "set"; exit } on && /read_usb_id/ { exit }' "$WORK/model")" set

# qminfo: "arfcn" carries the NR-ARFCN on 5G (up to 3279165), so it is
# not cut to 16 bits
new_case qminfo-arfcn-width
ok "arfcn field and stores" "$(grep -E '^ +guint[0-9]+ +arfcn;|info\.arfcn +=' "$TOP/packages/utils/qminfo/src/qminfo.c" | tr -s ' ' | tr '\n' '|')" " guint32 arfcn;| info.arfcn = nr_arfcn;| info.arfcn = earfcn;| info.arfcn = el->active_channel;| info.arfcn = el->active_channel;|"

# qminfo jstr (JSON string escaper): control characters in a network
# operator name or USB string become \u00XX (raw ones made the JSON
# invalid); UTF-8 bytes stay as they are; the output never passes the
# buffer and is not cut inside an escape
new_case qminfo-jstr
CC=$(command -v cc || command -v gcc || true)
if [ -n "$CC" ]; then
	{
		echo '#include <stdio.h>'
		echo '#include <string.h>'
		awk '/^static inline void jstr\(/ { on = 1 } on { print } on && /^}/ { exit }' "$TOP/packages/utils/qminfo/src/qminfo-helpers.h"
		echo 'int main(void) { char b[64], s[9]; memset(s, 0x55, sizeof s);'
		printf '%s\n' ' jstr(b, sizeof b, "Op\x01\n\"x\\ \xd0\x9c\xd0\xb5\xd0\xb3\xd0\xb0"); printf("%s|", b);'
		echo ' jstr(s, 8, "ab\ncd"); printf("%s|%d|", s, s[8] == 0x55); return 0; }'
	} > "$WORK/jstr.c"
	"$CC" -o "$WORK/jstr" "$WORK/jstr.c" > "$WORK/err" 2>&1 && "$WORK/jstr" > "$WORK/out"
	ok "escaped strings" "$(cat "$WORK/out")" 'Op\u0001\u000a\"x\\ Мега|ab|1|'
else
	echo "SKIP qminfo-jstr: no C compiler"
fi

# qminfo text mode: the LTE band of an EARFCN follows 3GPP TS 36.101 (the
# table was shifted from 5380 on, and a guint16 argument cut EARFCNs of
# band 65 and up), and an n78 channel is n78, not n77
new_case qminfo-bands
if [ -n "$CC" ]; then
	{
		echo '#include <stdio.h>'
		echo 'typedef unsigned int guint; typedef unsigned short guint16; typedef unsigned int guint32;'
		awk '/^static inline guint earfcn_to_lte_band\(/ { on = 1 } on { print } on && /^}/ { exit }' "$TOP/packages/utils/qminfo/src/qminfo-bands.h"
		awk '/^static inline guint nrarfcn_to_nr_band\(/ { on = 1 } on { print } on && /^}/ { exit }' "$TOP/packages/utils/qminfo/src/qminfo-bands.h"
		echo 'int main(void) { unsigned e[] = { 300, 5790, 6300, 9310, 66786, 68661 }; int i;'
		echo ' for (i = 0; i < 6; i++) printf("B%u ", earfcn_to_lte_band(e[i]));'
		echo ' printf("n%u n%u", nrarfcn_to_nr_band(627264), nrarfcn_to_nr_band(660000)); return 0; }'
	} > "$WORK/bands.c"
	"$CC" -o "$WORK/bands" "$WORK/bands.c" > "$WORK/err" 2>&1 && "$WORK/bands" > "$WORK/out"
	ok "bands" "$(cat "$WORK/out")" "B1 B17 B20 B28 B66 B71 n78 n77"
else
	echo "SKIP qminfo-bands: no C compiler"
fi

# LuCI themes: the request path is chosen by whoever makes the request
# (also a link to an unknown page, which renders the theme header); it
# goes into the data-page attribute escaped, in every theme
new_case themes-data-page
ok "unescaped data-page" "$(grep -rn 'data-page=' "$TOP"/luci/themes/*/luasrc/view/themes/*/header.htm | grep -v 'data-page="<%= pcdata(table.concat(disp.context.requestpath, "-")) %>"' | sed "s#$TOP/##")" ""
ok "themes checked" "$(grep -rl 'data-page=' "$TOP"/luci/themes/*/luasrc/view/themes/*/header.htm | grep -c .)" 4

# luci-app-ttl nftables backend: the ip/ip6 mangle and nat tables are
# shared (iptables-nft, mwan3, other packages keep rules there); a run
# removes only the chains it makes, never the tables
new_case ttl-nft-shared-tables
printf '#!/bin/sh\necho "nft $*" >> "$STUB_LOG"\n' > "$WORK/bin/nft"
chmod 755 "$WORK/bin/nft"
run_extract "$TOP/luci/applications/luci-app-ttl/root/usr/share/ttlnft.sh" ""
ok "tables deleted" "$(grep -c '^nft delete table' "$WORK/log")" 0
ok "own chains removed, then made" "$(grep -e '^nft flush chain ip ' -e '^nft delete chain ip ' "$WORK/log" | tr '\n' '|')" "nft flush chain ip mangle TTLFIX|nft delete chain ip mangle TTLFIX|nft flush chain ip mangle TTL_OUT|nft delete chain ip mangle TTL_OUT|nft flush chain ip mangle TTL_POST|nft delete chain ip mangle TTL_POST|nft flush chain ip nat PROXY|nft delete chain ip nat PROXY|nft flush chain ip nat FIXPROXY|nft delete chain ip nat FIXPROXY|"
rm -f "$WORK/bin/nft"

# luci-app-ttl iptables backend: ttl.sh sources ttlipt.sh before any
# section sets IPT, so the chain setup loops over $IPT ran zero times and
# no TTLFIX/TTL_OUT/TTL_POST/PROXY/FIXPROXY chain was made or hooked
new_case ttl-ipt-chains
for t in iptables ip6tables; do printf '#!/bin/sh\necho "%s $*" >> "$STUB_LOG"\n' "$t" > "$WORK/bin/$t"; chmod 755 "$WORK/bin/$t"; done
run_extract "$TOP/luci/applications/luci-app-ttl/root/usr/share/ttlipt.sh" ""
ok "chains made" "$(grep -c -e '-N TTLFIX$' -e '-N PROXY$' "$WORK/log")" "4"
ok "hooks added" "$(grep -c -e '-I PREROUTING -j TTLFIX$' -e '-I PREROUTING -j PROXY$' "$WORK/log")" "4"
rm -f "$WORK/bin/iptables" "$WORK/bin/ip6tables"

# luci-app-ttl init: stop removes the chains and hooks start made (there
# was no stop_service: the rules stayed after "stop" and "disable"), with
# nft or else iptables/ip6tables, and also runs through when nothing is set
# up (every stub command then fails)
new_case ttl-stop
sed -n '/^stop_service()/,/^}/p' "$TOP/luci/applications/luci-app-ttl/root/etc/init.d/ttl" | sed "s#/usr/sbin/nft#$WORK/ttlnft#" > "$WORK/ttlstop.sh"
mkdir -p "$WORK/ttlbin"
for t in nft iptables ip6tables logger; do printf '#!/bin/sh\necho "%s $*" >> "$STUB_LOG"\nexit $TTL_RC\n' "$t" > "$WORK/ttlbin/$t"; chmod 755 "$WORK/ttlbin/$t"; done
ttl_stop() { # RC
	: > "$WORK/log"
	env -i PATH="$WORK/ttlbin:$WORK/bin" STUB_LOG="$WORK/log" TTL_RC="$1" "$SH" -c '. "$1"; stop_service' sh "$WORK/ttlstop.sh" > /dev/null 2>&1
	echo "$(grep -c -e '^nft delete chain ' -e '^ip6\{0,1\}tables -t [a-z]* -X ' "$WORK/log")|$(grep -c -e ' -D [A-Z]* -j ' "$WORK/log")|$(grep -c '^logger ' "$WORK/log")"
}
cp "$WORK/ttlbin/nft" "$WORK/ttlnft"
ok "nft: own chains deleted" "$(ttl_stop 0)" "10|0|1"
ok "nft: nothing set up" "$(ttl_stop 1)" "10|0|1"
rm -f "$WORK/ttlnft"
ok "iptables: chains and hooks removed" "$(ttl_stop 0)" "10|8|1"
ok "iptables: nothing set up" "$(ttl_stop 1)" "10|8|1"

# luci-app-ttl proxy method with IPv6: nft and iptables need [addr]:port
# for an IPv6 DNAT target (the nft backend wrote addr:3128 for the lan
# address), and the port of a "[ipv6]:port" proxy is after the last ":"
new_case ttl-proxy-ipv6
for t in nft iptables ip6tables; do printf '#!/bin/sh\necho "%s $*" >> "$STUB_LOG"\n' "$t" > "$WORK/bin/$t"; chmod 755 "$WORK/bin/$t"; done
p=$(command -v head) && ln -s "$p" "$WORK/bin/head"
# ttlipt.sh keeps ip6tables only with /lib/modules/$(uname -r)/ip6table_nat.ko:
# the copy run here looks for it in the work dir
mkdir -p "$WORK/kmod" && : > "$WORK/kmod/ip6table_nat.ko"
sed "s#/lib/modules/\$(uname -r)#$WORK/kmod#" "$TOP/luci/applications/luci-app-ttl/root/usr/share/ttlipt.sh" > "$WORK/ttlipt.sh"
ttl_proxy() {
	env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" "$SH" -c '
		validate_ports() { :; }; validate_proxy() { :; }; validate_iface() { :; }; ifstatus() { :; }
		jsonfilter() { case "$2" in *ipv6*) echo 2001:db8::1 ;; *) echo 192.0.2.1 ;; esac; }
		. "$1"; : > "$STUB_LOG"
		method=proxy ports=all inet=ipv6 family=ip6 IPT=ip6tables ifn=lan DEV=br-lan iface= proxy="$2"
		method_proxy' sh "$1" "$2"
}
ttl_proxy "$TOP/luci/applications/luci-app-ttl/root/usr/share/ttlnft.sh" ""
ok "nft lan address" "$(grep -o 'dnat to .*' "$WORK/log")" "dnat to [2001:db8::1]:3128"
ttl_proxy "$TOP/luci/applications/luci-app-ttl/root/usr/share/ttlnft.sh" "[2001:db8::5]:8080"
ok "nft [ipv6]:port proxy" "$(grep -o 'daddr != [^ ]*' "$WORK/log")|$(grep -o 'dnat to .*' "$WORK/log")" "daddr != 2001:db8::5|dnat to [2001:db8::5]:8080"
ttl_proxy "$WORK/ttlipt.sh" "[2001:db8::5]:8080"
ok "ip6tables [ipv6]:port proxy" "$(grep -o '! -d [^ ]*' "$WORK/log" | head -n 1)|$(grep -o 'to-destination .*' "$WORK/log")" "! -d 2001:db8::5|to-destination [2001:db8::5]:8080"
ttl_proxy "$TOP/luci/applications/luci-app-ttl/root/usr/share/ttlnft.sh" ""
# without an iface the jump to FIXPROXY is for the lan device only (it
# matched every interface, so traffic to the router from the wan was
# redirected to the proxy)
ok "nft PROXY jump without iface" "$(grep -o 'PROXY .*jump FIXPROXY' "$WORK/log")" "PROXY iif br-lan jump FIXPROXY"
# with several IPv4 addresses on the interface the first one is used (the
# list went into the rule and broke it)
ttl_proxy4() {
	env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" "$SH" -c '
		validate_ports() { :; }; validate_proxy() { :; }; validate_iface() { :; }; ifstatus() { :; }
		jsonfilter() { printf "%s\n" 192.0.2.1 192.0.2.2; }
		. "$1"; : > "$STUB_LOG"
		method=proxy ports=all inet=ipv4 family=ip IPT=iptables ifn=lan DEV=br-lan iface= proxy=
		method_proxy' sh "$1"
}
ttl_proxy4 "$TOP/luci/applications/luci-app-ttl/root/usr/share/ttlnft.sh"
ok "nft first IPv4 address" "$(grep -o 'dnat to .*' "$WORK/log")" "dnat to 192.0.2.1:3128"
ttl_proxy4 "$WORK/ttlipt.sh"
ok "iptables first IPv4 address" "$(grep -o 'to-destination .*' "$WORK/log")" "to-destination 192.0.2.1:3128"
rm -f "$WORK/bin/nft" "$WORK/bin/iptables" "$WORK/bin/ip6tables" "$WORK/bin/head"

# cellled.sh: /usr/bin/cellled runs it again as soon as it ends; with no
# signal value (no modem, modem busy, mmcli error) it must still wait the
# configured timeout before it ends, or the daemon spins
new_case cellled-no-signal
printf '#!/bin/sh\necho "mmcli $*" >> "$STUB_LOG"\n' > "$WORK/bin/mmcli"
chmod 755 "$WORK/bin/mmcli"
printf '%s\n' 'cellled.@device[0].data_type=mm' 'cellled.@device[0].device_mm=0' 'cellled.@device[0].timeout=5' > "$WORK/uci"
env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" "$TOP/packages/net/cellled/root/usr/share/cellled.sh" > "$WORK/out" 2>&1
ok "waits before it ends" "$(grep -c '^mmcli ' "$WORK/log")|$(grep '^sleep' "$WORK/log")" "1|sleep 5"
rm -f "$WORK/bin/mmcli"

# cellled.sh set_led_rgb: a level range of one value (rssi_min = rssi_max)
# lights the LED fully; awk divided by zero, the level was empty and the
# script failed at $((255-LED_ON)) (the wrapper restarted it at once)
new_case cellled-rgb-range
extract packages/net/cellled/root/usr/share/cellled.sh '^set_led_rgb[(][)]' '^}' > "$WORK/rgbr.sh"
run_extract "$WORK/rgbr.sh" 'RSSI=50 RSSI_MIN=50 RSSI_MAX=50; set_led_rgb; echo "$LED_ON $STATE $((255-LED_ON))"; RSSI=60 RSSI_MIN=50 RSSI_MAX=70; set_led_rgb; echo "$LED_ON $STATE"'
ok "min = max|range" "$(tr '\n' '|' < "$WORK/out")" "255 true 0|128 true|"

# cellled.sh if_rgb: the LuCI page saves the PWM flag as use_pwm; the
# script must dim the RGB level by it
new_case cellled-use-pwm
printf '%s\n' 'cellled.@device[0].use_pwm=1' > "$WORK/uci"
{
	echo 'get_led_level() { :; }; set_led_rgb() { :; }'
	extract packages/net/cellled/root/usr/share/cellled.sh '^if_rgb[(][)]' '^}'
} > "$WORK/rgb.sh"
run_extract "$WORK/rgb.sh" 'TYPE=poor STATE=true LED_ON=55; if_rgb; echo "$R $G $B"'
ok "PWM level" "$(cat "$WORK/out")" "255 0 200"

# cellled.sh: an empty qmicli/uqmi answer is no signal value (awk used to
# turn the empty line into RSSI 180, capped to 100: full-signal LEDs with
# no modem)
new_case cellled-empty-qmi
for t in qmicli uqmi; do
	printf '#!/bin/sh\necho "%s $*" >> "$STUB_LOG"\n' "$t" > "$WORK/bin/$t"
	chmod 755 "$WORK/bin/$t"
done
for dt in qmi uqmi; do
	printf '%s\n' "cellled.@device[0].data_type=$dt" 'cellled.@device[0].device_qmi=/dev/cdc-wdm0' 'cellled.@device[0].timeout=5' > "$WORK/uci"
	: > "$WORK/log"
	extract packages/net/cellled/root/usr/share/cellled.sh '^get_data[(][)]' '^}' > "$WORK/gd.sh"
	run_extract "$WORK/gd.sh" 'get_data; echo "rssi=$RSSI"'
	ok "$dt: empty answer" "$(grep -c -e '^qmicli ' -e '^uqmi ' "$WORK/log")|$(grep '^rssi=' "$WORK/out")" "1|rssi="
done
rm -f "$WORK/bin/qmicli" "$WORK/bin/uqmi"

# cellled.sh without a timeout option (the LuCI field can be cleared):
# "sleep" with no argument returns at once and the daemon spins; the
# shipped default of 5 s applies
new_case cellled-no-timeout
printf '#!/bin/sh\necho "mmcli $*" >> "$STUB_LOG"\n' > "$WORK/bin/mmcli"
chmod 755 "$WORK/bin/mmcli"
printf '%s\n' 'cellled.@device[0].data_type=mm' 'cellled.@device[0].device_mm=0' > "$WORK/uci"
env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" "$TOP/packages/net/cellled/root/usr/share/cellled.sh" > "$WORK/out" 2>&1
ok "default wait" "$(grep '^sleep' "$WORK/log")" "sleep 5"
rm -f "$WORK/bin/mmcli"

# deepbot: OpenWrt's Lua (lnum, 32-bit integers) raises "integer
# expected" for %d with a number outside int32; Telegram user ids and
# supergroup chat ids (-100...) are such numbers, so ids are formatted
# with %.0f
new_case deepbot-id-format
ok "ids formatted with %d" "$(grep -nE 'user_id=%d|user=%d|chat=%d|by=%d|set_by=%d|`%d`|VALUES [(]%d,' "$TOP/packages/net/deepbot/files/usr/bin/deepbot.lua" | cut -d: -f1 | tr '\n' ' ')" ""
ok "ids formatted with %.0f" "$(grep -cE 'user_id=%[.]0f|user=%[.]0f|chat=%[.]0f|`%[.]0f`|VALUES [(]%[.]0f,' "$TOP/packages/net/deepbot/files/usr/bin/deepbot.lua")" 20

# nat64: the ICMPv6 checksum of a 4->6 translated packet is the upstream
# csum_ipv6_magic over the pseudo-header and the ICMPv6 data; no patch may
# sum the struct sk_buff itself (csum_partial(dst, ...))
new_case nat64-icmpv6-checksum
ok "checksum over the skb struct" "$(cat "$TOP"/packages/net/nat64/patches/*.patch 2> /dev/null | grep -c '^+.*csum_partial(dst,')" 0

# LuCI theme login pages: with an auth plugin (e.g. luci-plugin-2fa) the
# dispatcher passes auth_fields/auth_html/auth_assets/auth_message to the
# theme's sysauth template; a theme that drops them gives no OTP field and
# every login fails. Every theme with its own sysauth renders all four.
new_case themes-sysauth-plugins
for f in "$TOP"/luci/themes/*/ucode/template/themes/*/sysauth.ut "$TOP"/luci/themes/*/luasrc/view/themes/*/sysauth.htm; do
	[ -f "$f" ] || continue
	for v in auth_fields auth_html auth_assets auth_message; do
		grep -q "$v" "$f" || echo "${f#$TOP/} $v"
	done
done > "$WORK/out"
ok "plugin parts not rendered" "$(cat "$WORK/out")" ""

# patch-hunks.awk itself: a hunk with more lines than its header states
# (patch drops the extra ones) and one with fewer are both reported; a
# correct hunk followed by the format-patch signature is not
new_case patch-hunks-checker
printf '%s\n' '--- a/x.c' '+++ b/x.c' '@@ -1,2 +1,2 @@' ' a' '-b' '+c' '+d' > "$WORK/long.patch"
printf '%s\n' '--- a/x.c' '+++ b/x.c' '@@ -1,3 +1,3 @@' ' a' '-b' '+c' > "$WORK/short.patch"
printf '%s\n' '--- a/x.c' '+++ b/x.c' '@@ -1,2 +1,2 @@' ' a' '-b' '+c' '-- ' '2.43.0' '' > "$WORK/good.patch"
ok "bad hunks found" "$(for p in long short good; do awk -f "$TOP/tests/lib/patch-hunks.awk" "$WORK/$p.patch"; done | sed "s#$WORK/##g")" "long.patch:3 short.patch:3 "

# luci-app-smstools3 led.sh: smsd calls it with a spool file for RECEIVED and
# SENT; it runs as root, so a path outside /var/spool/sms must not be moved.
new_case smstools3-led-path
sed -e "s#/var/spool/sms#$WORK/spool/sms#g" -e "s#/usr/share/luci-app-smstools3/smscommand.sh#$WORK/none#" \
	-e "s#/etc/smstools3.user#$WORK/none#" \
	"$TOP/luci/applications/luci-app-smstools3/root/usr/share/luci-app-smstools3/led.sh" > "$WORK/led.sh"
mkdir -p "$WORK/spool/sms/incoming" "$WORK/spool/sms/sent"
rm -f "$WORK/spool/sms/incoming/"*
: > "$WORK/ledvictim"
: > "$WORK/spool/sms/incoming/GSM1.led"
env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" "$SH" "$WORK/led.sh" RECEIVED "$WORK/ledvictim" > /dev/null 2>&1
ok "file outside the spool kept" "$([ -f "$WORK/ledvictim" ] && echo kept)" kept
env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" "$SH" "$WORK/led.sh" RECEIVED "$WORK/spool/sms/incoming/../../../ledvictim" > /dev/null 2>&1
ok "dot-dot path kept" "$([ -f "$WORK/ledvictim" ] && echo kept)" kept
env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" "$SH" "$WORK/led.sh" RECEIVED "$WORK/spool/sms/incoming/GSM1.led" > /dev/null 2>&1
ok "spool message renamed" "$([ -f "$WORK/spool/sms/incoming/GSM1.led" ] || ls "$WORK/spool/sms/incoming" | grep -c '_GSM1.led$')" 1

# luci-app-ifb-shaper: leaf_qdisc is hidden while "Split" is on (it is on
# whenever one direction has its own qdisc), and form.js deletes a hidden
# option on save unless it has .retain; the init still uses leaf_qdisc for
# the direction left empty
new_case ifb-shaper-leaf-retain
ok "leaf_qdisc kept while split" "$(awk '/s.option\(form.Value, .leaf_qdisc.,/ { on = 1; next } on && /^\t\to = s.option/ { exit } on && /o.retain = true;/ { n++ } END { print n + 0 }' "$TOP/luci/applications/luci-app-ifb-shaper/htdocs/luci-static/resources/view/ifb-shaper/config.js")" 1

# luci-proto-hev2socks h2s.sh: hev-socks5-tunnel has no Unix socket client
# (the configured address is resolved to an IPv4/IPv6 sockaddr), so the
# Unix socket mode reports an error instead of starting a tunnel that
# cannot connect
new_case h2s-unix-socket
mkdir -p "$WORK/h2srun"
sed -e '/^\. \/lib\//d' -e '/^\. \.\.\/netifd-proto.sh/d' -e '/^init_proto /d' -e "s#/var/run/#$WORK/h2srun/#g" \
	"$TOP/luci/protocols/luci-proto-hev2socks/root/lib/netifd/proto/h2s.sh" > "$WORK/h2s.sh"
h2s_setup() { # H2S_<option>=VALUE...
	env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" "$@" "$SH" -c '
		INCLUDE_ONLY=1
		json_get_var() { eval "$1=\${H2S_$2-}"; }
		json_get_values() { :; }
		json_get_type() { eval "$1="; }
		proto_notify_error() { echo "error $*" >> "$STUB_LOG"; }
		proto_run_command() { echo "run $*" >> "$STUB_LOG"; }
		for f in proto_init_update proto_add_data proto_close_data proto_set_keep proto_send_update \
			proto_add_ipv4_address proto_add_ipv4_route proto_set_available proto_kill_command ip; do
			eval "$f() { :; }"
		done
		. "$0"; proto_h2s_setup h2s0' "$WORK/h2s.sh" > /dev/null 2>&1
}
h2s_setup H2S_use_socket=1 H2S_socket=/var/run/example.sock
ok "Unix socket mode refused" "$(cat "$WORK/log")" "error h2s0 UNIX_SOCKET_UNSUPPORTED"
# a username without a password is refused like a password without a
# username ("a && b || c && d" let it through)
: > "$WORK/log"
h2s_setup H2S_server=192.0.2.1 H2S_port=1080 H2S_username=user
ok "username without password refused" "$(grep -v '^uci ' "$WORK/log" | head -1)" "error h2s0 INVALID_AUTH"
: > "$WORK/log"
h2s_setup H2S_server=192.0.2.1 H2S_port=1080 H2S_password=secret
ok "password without username refused" "$(grep -v '^uci ' "$WORK/log" | head -1)" "error h2s0 INVALID_AUTH"
# a mark that is not a number is an error of the interface (an exit inside
# the config writer ended the handler silently and left a partial config)
: > "$WORK/log"
rm -f "$WORK/h2srun/"*/* 2> /dev/null
h2s_setup H2S_server=192.0.2.1 H2S_port=1080 H2S_mark=0x1
ok "mark not a number: error|config files" "$(grep -v '^uci ' "$WORK/log" | head -1)|$(find "$WORK/h2srun" -type f | grep -c .)" "error h2s0 INVALID_MARK|0"

# luci-theme-dashboard ACL: the dashboard reads only /proc/net/arp; a
# /proc/*/net/arp grant also let the session read the ARP table of every
# process's network namespace
new_case dashboard-acl-arp
ok "file read grants" "$(sed -n 's/^\t*"\(\/proc\/[^"]*\)": \[ "read" \],\{0,1\}$/\1/p' "$TOP/luci/themes/luci-theme-dashboard/root/usr/share/rpcd/acl.d/luci-theme-dashboard.json" | tr '\n' ' ')" "/proc/net/arp "

# luci-theme-dashboard header.ut: the template scope has no "node" (the
# dispatcher sets "dispatched", dispatcher.uc runtime.env.dispatched), so
# node?.css and node?.title were always empty
new_case dashboard-header-dispatched
ok "no node references" "$(grep -c 'node[?.]' "$TOP/luci/themes/luci-theme-dashboard/ucode/template/themes/dashboard/header.ut")|$(grep -c -e 'dispatched?.css' -e 'dispatched.css' -e 'striptags(dispatched?.title ??' "$TOP/luci/themes/luci-theme-dashboard/ucode/template/themes/dashboard/header.ut")" "0|3"

# qminfo src/Makefile: the CFLAGS and LDFLAGS OpenWrt passes in the
# environment (-Os, -fstack-protector, _FORTIFY_SOURCE, relro/now) reach the
# compile and link lines (CFLAGS := used to replace them); the package passes
# ARCH= so ARCH=aarch64 does not point pkg-config at the host's multiarch dir
new_case qminfo-target-flags
if command -v make > /dev/null 2>&1; then
	q=$(cd "$TOP/packages/utils/qminfo/src" && env -i PATH="$PATH" CFLAGS=-fexample-cflag LDFLAGS=-Wl,-z,example \
		make -n -s CC=cc PKG_CONFIG=true qminfo 2> /dev/null)
	ok "compile and link flags" "$(printf '%s\n' "$q" | grep -c -e '-fexample-cflag.* -c -o qminfo.o' -e '-fexample-cflag -Wl,-z,example -o qminfo ')" 2
else
	echo "SKIP qminfo-target-flags: no make"
fi
ok "ARCH cleared for src/Makefile" "$(grep -c '^MAKE_FLAGS += ARCH=$' "$TOP/packages/utils/qminfo/Makefile")" 1

# imei_generator: "-m" without a value read argv past argc (strlen(NULL))
new_case imei-generator-m-no-value
if command -v cc > /dev/null 2>&1 && cc -o "$WORK/imeigen" "$TOP/packages/telephony/imei_generator/src/imei_generator.c" 2> /dev/null; then
	"$WORK/imeigen" -m > /dev/null 2>&1
	ok "exit status of -m without a value" "$?" 255
else
	echo "SKIP imei-generator-m-no-value: no C compiler"
fi

# qemu-vms release_pci warning printed the shell PID ($$) before the driver name
new_case qemu-vms-release-pci-log
ok "no \$\$ in qemu-vms log lines" "$(grep -c 'logger .*\$\$' "$TOP/packages/utils/qemu-vms/root/etc/init.d/qemu-vms")" 0

# mwan3-autobalancer: the daemon reads its config once at start; without a
# procd "file" param a reload sees an unchanged instance and keeps it running
new_case mwan3-autobalancer-reload
printf 'mwan3_autobalancer.main.enabled=1\n' > "$WORK/uci"
sed -e '/^#!/d' -e 's/^USE_PROCD=.*//' -e 's/^START=.*//' "$TOP/packages/net/mwan3-autobalancer/root/etc/init.d/mwan3-autobalancer" > "$WORK/mab.init"
env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" "$SH" -c '
	config_load() { :; }
	config_get_bool() { eval "$1=1"; }
	procd_open_instance() { :; }; procd_close_instance() { :; }
	procd_set_param() { echo "param $*" >> "$STUB_LOG"; }
	. "$0"; start_service' "$WORK/mab.init" > /dev/null 2>&1
ok "config file watched" "$(grep -c '^param file /etc/config/mwan3_autobalancer$' "$WORK/log")" 1
# the shipped config keeps the daemon off and in observe mode, as the
# README and the io.uc fallbacks say (enabled 1 / observe 0 rewrote the
# mwan3 chain right after install): start_service with the options read
# from the shipped file starts no instance
MABC="$TOP/packages/net/mwan3-autobalancer/root/etc/config/mwan3_autobalancer"
: > "$WORK/log"
env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" MABC="$MABC" "$SH" -c '
	config_load() { :; }
	config_get_bool() { v=$(sed -n "s/^[[:space:]]*option $3 .\([01]\).*/\1/p" "$MABC"); eval "$1=\${v:-\$4}"; }
	procd_open_instance() { echo open >> "$STUB_LOG"; }; procd_close_instance() { :; }
	procd_set_param() { :; }
	. "$0"; start_service' "$WORK/mab.init" > /dev/null 2>&1
ok "shipped config: instances started" "$(grep -c '^open$' "$WORK/log")" 0
ok "shipped config: observe" "$(sed -n "s/^[[:space:]]*option observe .\([01]\).*/\1/p" "$MABC")" 1

# n2n: every package calls Package/n2n/Default; the define was named
# .../default, so the call expanded to nothing (no TITLE/SECTION/+libcap)
new_case n2n-default-define
ok "called define exists" "$(grep -c '^define Package/n2n/Default$' "$TOP/packages/net/n2n/Makefile")|$(grep -c 'call Package/n2n/Default)' "$TOP/packages/net/n2n/Makefile")" "1|4"

# natflow-boot: with kmod-natflow not loaded, start/stop wrote regular
# files at the /dev control node paths (the hotplug script then exits early)
new_case natflow-no-kmod
mkdir -p "$WORK/natdev"
sed -e '/^#!/d' -e "s#/dev/natflow_#$WORK/natdev/natflow_#g" "$TOP/packages/net/natflow/files/natflow-boot.init" > "$WORK/natflow.init"
env -i PATH="$WORK/bin" "$SH" -c '
	config_load() { :; }; config_get_bool() { eval "$1=1"; }; config_get() { eval "$1=\"\$4\""; }
	config_foreach() { :; }; config_list_foreach() { :; }
	. "$0"; start; stop' "$WORK/natflow.init" > /dev/null 2>&1
ok "no files at the control node paths" "$(ls "$WORK/natdev" | wc -l | tr -d ' ')" 0

# ndpi-netfilter 0001: "grep -qc" prints no count, so the ifeq (...,1) that
# enables USE_HACK_USERID could never match
new_case ndpi-userid-count
ok "userid probe prints the count" "$(grep -c '^+ifeq.*grep -qc userid' "$TOP"/packages/net/ndpi-netfilter/patches/0001*)|$(grep -c '^+ifeq.*grep -c userid' "$TOP"/packages/net/ndpi-netfilter/patches/0001*)" "0|1"

# luci-proto-openvpn: the raw .ovpn config (inline keys) is written 0600,
# not with the fs.write default 0644
new_case openvpn-config-mode
ok "config written 0600" "$(grep -c 'fs.write(config_name, value, 0o600)' "$TOP/luci/protocols/luci-proto-openvpn/htdocs/luci-static/resources/protocol/openvpn.js")" 1

# shipped /etc/config files are declared as conffiles (an opkg upgrade
# otherwise replaces the edited file with the default)
new_case conffiles-declared
ok "conffiles entries" "$(cat "$TOP/packages/net/torrserver/Makefile" "$TOP/packages/net/totd/Makefile" "$TOP/packages/net/mwan3-autobalancer/Makefile" "$TOP/packages/net/mwan3-ledhelper/Makefile" | awk '/^define Package\/.*\/conffiles$/ { on = 1; next } on && /^endef/ { on = 0 } on { printf "%s ", $0 }')" "/etc/config/torrserver /etc/config/totd /etc/config/mwan3_autobalancer /etc/config/mwan3_led /etc/config/mwan3_led "

# libopenssl-gost provider: libssl 3.5 offers the GOST TLS 1.2 suites only
# through legacy ENGINE ASN1 methods, so the description says GOST TLS needs
# the engine package
new_case gost-provider-tls-note
ok "provider description names the engine for TLS" "$(awk '/^define Package\/libopenssl-gost-provider\/description$/ { on = 1; next } on && /^endef/ { exit } on && /GOST TLS 1.2 cipher suites need libopenssl-gost-engine/ { n++ } END { print n + 0 }' "$TOP/packages/libs/libopenssl-gost/Makefile")" 1

# luci-proto-openvpn: the option is askpass, the name the openvpn netifd
# proto reads (openvpn.sh); uci-defaults moves an old askpass_file value
new_case openvpn-askpass
ok "LuCI option name" "$(grep -c -e "name: 'askpass'," "$TOP/luci/protocols/luci-proto-openvpn/htdocs/luci-static/resources/protocol/openvpn.js")|$(grep -c askpass_file "$TOP/luci/protocols/luci-proto-openvpn/htdocs/luci-static/resources/protocol/openvpn.js")" "1|0"
printf '%s\n' "network.vpn1=interface" "network.vpn1.askpass_file=/etc/openvpn/pass" "network.vpn2=interface" "network.vpn2.askpass_file=/etc/old" "network.vpn2.askpass=/etc/new" > "$WORK/uci"
env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" "$TOP/luci/protocols/luci-proto-openvpn/root/etc/uci-defaults/50-luci-proto-openvpn-askpass" > /dev/null 2>&1
ok "uci-defaults migration" "$(grep askpass "$WORK/uci" | sort | tr '\n' ' ')" "network.vpn1.askpass=/etc/openvpn/pass network.vpn2.askpass=/etc/new "

# openvpn-dns-hotplug 90-dns (proto none): "down" removes only the DNS
# servers and search domains that "up" added, as the marker records them;
# dns set by hand blocks up and stays, a dns_search set by hand stays (up
# and down deleted both whole lists). The marker is under /etc and kept by
# sysupgrade: the DNS is committed, so a marker in /var/run was lost on
# reboot and the pushed DNS then stayed for good
new_case openvpn-dns-down
OD="$WORK/od"
mkdir -p "$OD/bin" "$OD/run"
sed -e "s#/var/run/#$OD/run/#g" -e "s#/etc/openvpn-dns#$OD/etc/openvpn-dns#g" "$TOP/packages/net/openvpn-dns-hotplug/root/etc/hotplug.d/openvpn/90-dns" > "$OD/90-dns"
printf '%s\n' '#!/bin/sh' 'echo "{}"' > "$OD/bin/ifstatus"
printf '%s\n' '#!/bin/sh' 'echo "$(basename "$0") $*" >> "$STUB_LOG"' > "$OD/bin/logger"
cp "$OD/bin/logger" "$OD/bin/reload_config"
chmod 755 "$OD/bin/"*
for t in touch basename env; do p=$(command -v $t) && ln -s "$p" "$OD/bin/$t"; done
echo none > "$OD/proto"
od_run() { # ACTION [VAR=VALUE...]
	a=$1
	shift
	env -i PATH="$OD/bin:$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" JSONFILTER_OUT="$OD/proto" \
		ACTION="$a" config=vpn1.conf dev=tun0 foreign_option_1='dhcp-option DNS 192.0.2.53' "$@" "$SH" "$OD/90-dns" > /dev/null 2>&1
}
od_db() { # extra lines
	printf '%s\n' "openvpn.vpn1.config=/etc/openvpn/vpn1.conf" "network.vpn.device=tun0" "$@" > "$WORK/uci"
}
od_state() {
	echo "$(grep '^network.vpn.dns' "$WORK/uci" | tr '\n' ' ')|$(cat "$OD/etc/openvpn-dns/"* "$OD/run/"* 2>/dev/null | tr '\n' ' ')"
}
od_db "network.vpn.dns=198.51.100.1"
od_run up
ok "dns set by hand blocks up" "$(od_state)" "network.vpn.dns=198.51.100.1 |"
od_run down
ok "dns set by hand kept" "$(od_state)" "network.vpn.dns=198.51.100.1 |"
od_db
od_run up
ok "pushed dns set and recorded" "$(od_state)" "network.vpn.dns=192.0.2.53 |dns 192.0.2.53 "
od_run down
ok "pushed dns removed" "$(od_state)" "|"
od_run up
rm -f "$OD/run/"*
od_run up foreign_option_1='dhcp-option DNS 192.0.2.54'
ok "up after a reboot replaces the pushed dns" "$(od_state)" "network.vpn.dns=192.0.2.54 |dns 192.0.2.54 "
od_run down
ok "pushed dns removed after a reboot" "$(od_state)" "|"
od_db "network.vpn.dns_search=example.com"
od_run up foreign_option_2='dhcp-option DOMAIN example.invalid' foreign_option_3='dhcp-option DOMAIN example.com'
ok "domain set by hand not recorded" "$(od_state)" "network.vpn.dns_search=example.com network.vpn.dns=192.0.2.53 network.vpn.dns_search=example.invalid |dns 192.0.2.53 dns_search example.invalid "
od_run down
ok "domain set by hand kept" "$(od_state)" "network.vpn.dns_search=example.com |"
# the interface is the one whose device is $dev as a whole (a pattern
# match also took vpn10 on tun10 for tun1, and both names went to ifstatus)
printf '%s\n' "openvpn.vpn1.config=/etc/openvpn/vpn1.conf" "network.vpn10=interface" "network.vpn10.device='tun10'" \
	"network.vpn=interface" "network.vpn.device='tun1'" > "$WORK/uci"
od_run up dev=tun1
ok "device tun1, not tun10" "$(grep -c '\.dns=' "$WORK/uci")|$(grep -c '^network.vpn.dns=192.0.2.53$' "$WORK/uci")" "1|1"
od_run down dev=tun1
od_db "network.vpn.dns=192.0.2.53" "network.vpn.dns_search=example.invalid"
touch "$OD/run/openvpn-dns.vpn"
od_run down
ok "old marker: both lists removed" "$(od_state)" "|"
ok "sysupgrade keeps the marker" "$(cat "$TOP/packages/net/openvpn-dns-hotplug/root/lib/upgrade/keep.d/openvpn-dns-hotplug")" "/etc/openvpn-dns/"

# ndpi-netfilter: xt_ndpi does not build without the conntrack destroy hook
# kernel patch or livepatch (src/main.c #error), which OpenWrt kernels lack;
# both packages depend on BROKEN so they are not offered
new_case ndpi-broken
ok "packages depend on BROKEN" "$(grep -c '^  DEPENDS:=@BROKEN ' "$TOP/packages/net/ndpi-netfilter/Makefile")" 2

# qemu-vms VNC: no password by default, so it listens on 127.0.0.1 unless
# vnc_listen is set; with vnc_password_file it adds password=on and
# vnc-password.sh sets the password over QMP from a 0600 file (never argv)
new_case qemu-vms-vnc
extract packages/utils/qemu-vms/root/etc/init.d/qemu-vms '^	local vnc_opts=""$' '^	fi$' > "$WORK/vnc.sh"
vnc_args() {
	env -i PATH="$WORK/bin" VLOG="$WORK/vnc.log" display_type=vnc vnc_port=5902 vnc_listen="$1" vnc_password_file="$2" \
		"$SH" -c 'logger() { echo "$*" >> "$VLOG"; }; f() { . "$0"; echo "$vnc_opts"; }; f' "$WORK/vnc.sh"
}
ok "default listen" "$(vnc_args 127.0.0.1 '')" "-vnc 127.0.0.1:2,websocket=127.0.0.1:6902"
# the password reaches QEMU as a secret object read from the file on every
# start, so a respawned QEMU has it (it was set over QMP once, after the
# init start only; a respawn left VNC without a password)
mkdir -p "$WORK/vncpw"
printf 'a"b\\c' > "$WORK/vncpw/pw"
chmod 600 "$WORK/vncpw/pw"
ok "with password file" "$(vnc_args 192.0.2.1 "$WORK/vncpw/pw")" "-object secret,id=vncpw,file=$WORK/vncpw/pw,format=raw -vnc 192.0.2.1:2,websocket=192.0.2.1:6902,password-secret=vncpw"
chmod 644 "$WORK/vncpw/pw"
ok "file not 0600: locked" "$(vnc_args 192.0.2.1 "$WORK/vncpw/pw")" "-vnc 192.0.2.1:2,websocket=192.0.2.1:6902,password=on"
ok "missing file: locked" "$(vnc_args 192.0.2.1 "$WORK/vncpw/none")" "-vnc 192.0.2.1:2,websocket=192.0.2.1:6902,password=on"
printf 'secret\n' > "$WORK/vncpw/nl"
chmod 600 "$WORK/vncpw/nl"
: > "$WORK/vnc.log"
: "$(vnc_args 192.0.2.1 "$WORK/vncpw/nl")"
ok "trailing newline warned" "$(grep -c 'ends with a newline' "$WORK/vnc.log")" "1"
ok "vnc_listen default 127.0.0.1" "$(grep -c '^	config_get vnc_listen "$cfg" vnc_listen 127.0.0.1$' "$TOP/packages/utils/qemu-vms/root/etc/init.d/qemu-vms")" 1

# qemu-vms start_vm: a VM that is already running still declares its procd
# instance (with the same command). procd stops every instance a "service
# set" call leaves out, so "/etc/init.d/qemu-vms start" or "reload" stopped
# the running VMs; the running VM's passthrough devices are not unbound again
new_case qemu-vms-start-running
sed -n '/^host_log()/,/^release_pci()/p' "$TOP/packages/utils/qemu-vms/root/etc/init.d/qemu-vms" | sed '$d' > "$WORK/qvinit.sh"
mkdir -p "$WORK/qvs"
# the stand-in ends its own sleep on TERM: a sleep left behind outlived the
# test run and kept its open files (the caller's lock) for 30 s
printf '%s\n' '#!/bin/sh' "trap 'kill \$! 2> /dev/null; exit 0' TERM" 'sleep 30 &' 'wait' > "$WORK/qvs/qemu-system-x86_64"
"$SH" "$WORK/qvs/qemu-system-x86_64" &
qpid=$!
echo "$qpid" > "$WORK/qvs/vm1.pid"
qv_start() {
	env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" "$SH" -c '
		STATUS_DIR=$1; LOG_DIR=$1
		logger() { :; }
		config_get() { eval "$1=\${3}_\$4"; case $3 in enabled) eval "$1=1";; image) eval "$1=/x.img";; display_type) eval "$1=serial";; vnc_port|vnc_password_file|cdrom) eval "$1=";; *) eval "$1=\${4:-v}";; esac; }
		config_get_bool() { eval "$1=1"; }
		config_list_foreach() { echo "foreach $2 $3" >> "$STUB_LOG"; }
		procd_open_instance() { echo "instance $1"; }
		procd_set_param() { echo "param $*"; }; procd_close_instance() { :; }
		. "$0"; start_vm vm1' "$WORK/qvinit.sh" "$WORK/qvs" 2>&1
}
qv_start > "$WORK/qv-running"
ok "running VM declared" "$(grep -c '^instance qemu-vm1$' "$WORK/qv-running")" 1
ok "passthrough unbinding skipped" "$(grep -c 'foreach usb_passthrough _unbind_usb_host' "$WORK/log")" 0
kill "$qpid" 2> /dev/null
wait "$qpid" 2> /dev/null
: > "$WORK/log"
qv_start > "$WORK/qv-stopped"
ok "stopped VM declared" "$(grep -c '^instance qemu-vm1$' "$WORK/qv-stopped")|$(grep -c 'foreach usb_passthrough _unbind_usb_host' "$WORK/log")" "1|1"
# procd keeps an instance running only when its command is unchanged
ok "same instance params when running" "$(grep -c '^param command .*qemu-system-x86_64' "$WORK/qv-running")|$(grep '^param ' "$WORK/qv-running" | cksum)" "1|$(grep '^param ' "$WORK/qv-stopped" | cksum)"

# qemu-vms start_vm: the disk image and the CD-ROM image reach QEMU as one
# argument each, and a "," in the disk path is doubled (QEMU's escape in
# -drive); a blank split the path and a "," started a new -drive option.
# Without an image there is no disk: "-drive file=,if=virtio" stopped QEMU.
new_case qemu-vms-image-paths
for bus in virtio scsi noimage; do
	env -i PATH="$WORK/bin" BUS=$bus "$SH" -c '
		STATUS_DIR=$1; LOG_DIR=$1
		logger() { :; }
		config_get() { case $3 in image) [ "$BUS" = noimage ] && eval "$1=" || eval "$1=\"/mnt/vm disk,1.img\"";; cdrom) eval "$1=\"/mnt/iso dir/x,y.iso\"";; disk_bus) [ "$BUS" = noimage ] && eval "$1=scsi" || eval "$1=\$BUS";; display_type) eval "$1=serial";; vnc_port|vnc_password_file) eval "$1=";; *) eval "$1=\${4:-v}";; esac; }
		config_get_bool() { eval "$1=1"; }
		config_list_foreach() { :; }
		procd_open_instance() { :; }
		procd_set_param() { [ "$1" = command ] && for a; do echo "$a"; done; }; procd_close_instance() { :; }
		. "$0"; start_vm vm1' "$WORK/qvinit.sh" "$WORK/qvs" 2>&1 | grep -A1 -e '^-drive$' -e '^-cdrom$' -e '^-device$' | grep -v '^--$' | tr '\n' '|'
	echo
done > "$WORK/out"
ok "virtio disk and cdrom arguments" "$(sed -n 1p "$WORK/out")" "-drive|file=/mnt/vm disk,,1.img,if=virtio|-cdrom|/mnt/iso dir/x,y.iso|-device|virtio-rng-pci|"
ok "scsi disk arguments" "$(sed -n 2p "$WORK/out")" "-device|virtio-scsi-pci,id=scsi0|-drive|file=/mnt/vm disk,,1.img,if=none,id=drive0|-device|scsi-hd,drive=drive0,bus=scsi0.0|-cdrom|/mnt/iso dir/x,y.iso|-device|virtio-rng-pci|"
ok "no image: cdrom only" "$(sed -n 3p "$WORK/out")" "-cdrom|/mnt/iso dir/x,y.iso|-device|virtio-rng-pci|"

# qemu-vms PCI passthrough binds every device of the IOMMU group to
# vfio-pci, but a PCI bridge of the group (class 0x0604) stays with its
# driver: it was unbound too, cutting the host off what is behind it. The
# shipped _add_pci runs on a fake sysfs (an endpoint and a bridge).
new_case qemu-vms-pci-bridge
QP="$WORK/qp"
G="$QP/sys/kernel/iommu_groups/7"
mkdir -p "$G/devices/0000:01:00.0" "$G/devices/0000:00:01.0" "$QP/sys/bus/pci/devices" "$QP/sys/bus/pci/drivers/vfio-pci" "$QP/drv/nouveau" "$QP/drv/pcieport" "$QP/run"
ln -s "$G/devices/0000:01:00.0" "$QP/sys/bus/pci/devices/0000:01:00.0"
ln -s "$G" "$G/devices/0000:01:00.0/iommu_group"
echo 0x030000 > "$G/devices/0000:01:00.0/class"
echo 0x060400 > "$G/devices/0000:00:01.0/class"
ln -s "$QP/drv/nouveau" "$G/devices/0000:01:00.0/driver"
ln -s "$QP/drv/pcieport" "$G/devices/0000:00:01.0/driver"
sed -e "s#/sys/#$QP/sys/#g" "$WORK/qvinit.sh" > "$QP/init.sh"
env -i PATH="$WORK/bin" "$SH" -c '
	STATUS_DIR=$1/run; LOG_DIR=$1/run; cfg=vm1; running=0; pci_opts=
	logger() { :; }; sleep() { :; }; basename() { echo "${1##*/}"; }; readlink() { command -p readlink "$@"; }
	config_get() { eval "$1=01:00.0"; }
	. "$0"; _add_pci p1; echo "$pci_opts"' "$QP/init.sh" "$QP" > "$WORK/out" 2>&1
ok "endpoint unbound, recorded and overridden" "$(cat "$QP/drv/nouveau/unbind" "$QP/run/pci-orig-driver-0000:01:00.0" "$G/devices/0000:01:00.0/driver_override" 2> /dev/null | tr '\n' '|')" "0000:01:00.0nouveau|vfio-pci|"
ok "bridge left bound" "$(ls "$QP/drv/pcieport" "$QP/run" | grep -c -F -e unbind -e 0000:00:01.0)$(ls "$G/devices/0000:00:01.0" | grep -c driver_override)" "00"
ok "vfio-pci device option" "$(tail -n 1 "$WORK/out")" " -device vfio-pci,host=01:00.0"

# qemu-vms USB passthrough: _unbind_usb_host records the driver of the
# device and of each interface before it unbinds them, so that
# release_usb_passthrough can bind them back (nothing was recorded, and
# release_usb left the device unbound until a reboot)
new_case qemu-vms-usb-release
QVI="$TOP/packages/utils/qemu-vms/root/etc/init.d/qemu-vms"
{ sed -n '/^_unbind_usb_host()/,/^}/p' "$QVI"; sed -n '/^_release_usb_node()/,/^}/p' "$QVI"; sed -n '/^release_usb()/,/^}/p' "$QVI"; } | sed "s#/sys/#$WORK/sys/#g" > "$WORK/usb.sh"
U="$WORK/sys/bus/usb"
mkdir -p "$U/drivers/usb" "$U/drivers/rtl8xxxu" "$U/devices/1-1" "$U/devices/1-1:1.0" "$WORK/qvu"
printf '0bda\n' > "$U/devices/1-1/idVendor"; printf 'c811\n' > "$U/devices/1-1/idProduct"
ln -s "$U/drivers/usb" "$U/devices/1-1/driver"
ln -s "$U/drivers/rtl8xxxu" "$U/devices/1-1:1.0/driver"
mkdir -p "$WORK/usbbin"
for t in basename readlink; do p=$(command -v $t) && ln -sf "$p" "$WORK/usbbin/$t"; done
env -i PATH="$WORK/bin:$WORK/usbbin" "$SH" -c '
	STATUS_DIR=$1; cfg=vm1
	logger() { :; }; host_log() { :; }
	config_get() { case $3 in vendor_id) eval "$1=0bda";; product_id) eval "$1=c811";; esac; }
	. "$0"; _unbind_usb_host usb1
	rm "$2/devices/1-1/driver" "$2/devices/1-1:1.0/driver"
	release_usb 0bda c811' "$WORK/usb.sh" "$WORK/qvu" "$U" > /dev/null 2>&1
ok "unbound" "$(cat "$U/drivers/usb/unbind" 2> /dev/null)|$(cat "$U/drivers/rtl8xxxu/unbind" 2> /dev/null)" "1-1|1-1:1.0"
ok "bound back to the recorded drivers" "$(cat "$U/drivers/usb/bind" 2> /dev/null)|$(cat "$U/drivers/rtl8xxxu/bind" 2> /dev/null)|$(ls "$WORK/qvu")" "1-1|1-1:1.0|"

# qemu-ifup removes only the empty bridges it created itself whose qemu-vms
# network section is gone (it removed every empty bridge that had no
# "config device" section: docker0, hand-made bridges, the br-<name> of an
# old-style "option type bridge" interface)
new_case qemu-ifup-bridges
QN="$WORK/qn"
mkdir -p "$QN/run" "$QN/net/br-lan/brif" "$QN/net/br-old/brif" "$QN/net/docker0/brif" "$QN/net/br-gone/brif" "$QN/net/br-tap/brif" "$QN/net/br-tap/brif/tap1"
cat > "$QN/functions.sh" << 'EOS'
config_load() { CONF=$1; }
config_foreach() { case $CONF in network) $1 lanbr ;; qemu-vms) $1 tap1 ;; esac; }
config_get() { case "$CONF.$2.$3" in network.lanbr.type) eval "$1=bridge" ;; network.lanbr.name) eval "$1=br-lan" ;; qemu-vms.tap1.bridge) eval "$1=br-tap" ;; *) eval "$1=" ;; esac; }
EOS
sed -e "s#/lib/functions.sh#$QN/functions.sh#" -e "s#/var/run/qemu-vms#$QN/run#" -e "s#/sys/devices/virtual/net#$QN/net#g" \
	"$TOP/packages/utils/qemu-vms/root/etc/qemu-ifup" > "$QN/qemu-ifup"
printf '%s\n' '#!/bin/sh' 'echo "ip $*" >> "$STUB_LOG"' '[ "$2" != show ]' > "$WORK/bin/ip"
printf '%s\n' '#!/bin/sh' ':' > "$WORK/bin/logger"
chmod 755 "$WORK/bin/ip" "$WORK/bin/logger"
env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" "$SH" "$QN/qemu-ifup" tap2 br-new > /dev/null 2>&1
ok "created bridge recorded" "$(cat "$QN/run/created-bridges" 2> /dev/null)" "br-new"
# QEMU passes the tap down; the script sets it up (it never did)
ok "tap set up (bridge given)" "$(grep -c '^ip link set tap2 up$' "$WORK/log")" 1
printf 'br-gone\nbr-tap\n' > "$QN/run/created-bridges"
: > "$WORK/log"
env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" "$SH" "$QN/qemu-ifup" tap0 > /dev/null 2>&1
ok "tap set up (no bridge)" "$(grep -c '^ip link set tap0 up$' "$WORK/log")" 1
ok "bridges deleted" "$(grep 'ip link delete' "$WORK/log" | tr '\n' ' ')" "ip link delete br-gone "
ok "record left" "$(tr '\n' ' ' < "$QN/run/created-bridges")" "br-tap "
rm -f "$WORK/bin/ip" "$WORK/bin/logger"

# pingcontrol: an interface that never gets a device (modem not attached)
# counts as lost, so the ifdown/ifup recovery runs (the script waited for
# l3_device before its first ping, forever, and never recovered it)
new_case pingcontrol-no-device
PC="$WORK/pc"
mkdir -p "$PC/bin"
printf '%s\n' 'json_load() { J=$1; }' 'json_get_var() { eval "$1=\${L3DEV:-}"; }' > "$PC/jshn.sh"
sed -e "s#/usr/share/libubox/jshn.sh#$PC/jshn.sh#" -e 's#/bin/ping#ping#g' "$TOP/packages/net/pingcontrol/files/pingcontrol" > "$PC/pingcontrol"
printf '%s\n' '#!/bin/sh' 'echo "ubus $*" >> "$STUB_LOG"' 'echo "{}"' > "$PC/bin/ubus"
printf '%s\n' '#!/bin/sh' 'echo "ping $*" >> "$STUB_LOG"' 'exit 1' > "$PC/bin/ping"
printf '%s\n' '#!/bin/sh' 'echo "logger $*" >> "$STUB_LOG"' > "$PC/bin/logger"
printf '%s\n' '#!/bin/sh' 'echo reboot >> "$STUB_LOG"' > "$PC/bin/reboot"
# the 8th sleep ends the endless loop
printf '%s\n' '#!/bin/sh' 'echo "sleep $*" >> "$STUB_LOG"' '[ "$(grep -c "^sleep" "$STUB_LOG")" -lt 8 ] || kill "$PPID"' > "$PC/bin/sleep"
chmod 755 "$PC/bin/"*
p=$(command -v wc) && ln -s "$p" "$PC/bin/wc"
printf '%s\n' pingcontrol.pc.iface=internet pingcontrol.pc.check_period=30 pingcontrol.pc.testip=192.0.2.1 pingcontrol.pc.sw_before_modres=3 pingcontrol.pc.sw_before_sysres=0 > "$WORK/uci"
: "$(env -i PATH="$PC/bin:$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" "$PC/pingcontrol" pc 2>&1)"
ok "ifdown/ifup without a device" "$(grep -c '^ubus call network.interface.internet down$' "$WORK/log")|$(grep -c '^ping' "$WORK/log")" "2|0"
: > "$WORK/log"
: "$(env -i PATH="$PC/bin:$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" L3DEV=wwan0 "$SH" "$PC/pingcontrol" pc 2>&1)"
ok "pings on the device" "$(grep -c '^ping -w5 -c1 -s8 -I wwan0 192.0.2.1$' "$WORK/log")|$(grep -c '^ubus call network.interface.internet down$' "$WORK/log")" "6|2"

# luci.qemu-vms console_open: the writable ttyd console listens on the LAN
# device only (lo without one) and requires a per-session credential, which
# is returned to LuCI and kept in a 0600 file
new_case qemu-vms-ttyd
extract luci/applications/luci-app-qemu-vms/root/usr/libexec/rpcd/luci.qemu-vms '^console_open' '^}$' > "$WORK/ttyd.sh"
mkdir -p "$WORK/qv"
printf '%s\n' '#!/bin/sh' 'echo "ttyd $*" >> "$STUB_LOG"' > "$WORK/bin/ttyd"
printf '%s\n' '#!/bin/sh' ':' > "$WORK/bin/netstat"
chmod 755 "$WORK/bin/ttyd" "$WORK/bin/netstat"
if command -v python3 > /dev/null 2>&1 && python3 -c 'import os,socket,sys; os.chdir(sys.argv[1]); s=socket.socket(socket.AF_UNIX); s.bind("qemu-vm1.sock")' "$WORK/qv"; then
	env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" "$SH" -c '
		STATUS_DIR=$1
		json_init() { :; }; json_dump() { :; }
		json_add_boolean() { echo "json $1=$2"; }; json_add_int() { echo "json $1=$2"; }; json_add_string() { echo "json $1=$2"; }
		find_free_port() { echo 8123; }
		network_get_device() { eval "$1=br-lan"; }
		. "$0"; console_open vm1; wait' "$WORK/ttyd.sh" "$WORK/qv" > "$WORK/out" 2>&1
	pw=$(cat "$WORK/qv/vm1.ttyd.cred" 2> /dev/null)
	ok "ttyd argv" "$(sed "s/$pw/PW/" "$WORK/log")" "ttyd -W -i br-lan -p 8123 -c vm:PW -o /usr/bin/vm-console vm1"
	ok "password 24 hex, file 0600, returned" "$(printf '%s' "$pw" | grep -c '^[0-9a-f]\{24\}$')|$(ls -l "$WORK/qv/vm1.ttyd.cred" | sed 's/^\(..........\).*/\1/')|$(grep -c "^json password=$pw$" "$WORK/out")" "1|-rw-------|1"
else
	echo "SKIP qemu-vms-ttyd: no python3 to make a socket"
fi
rm -f "$WORK/bin/ttyd" "$WORK/bin/netstat"

# luci.qemu-vms readlog sends the log of a VM; the name comes from the
# caller (the read ACL), and "../x" sent the *.log files outside the log
# directory. A name is a uci section name now (letters, digits, "_").
new_case qemu-vms-readlog
extract luci/applications/luci-app-qemu-vms/root/usr/libexec/rpcd/luci.qemu-vms '^readlog' '^}$' > "$WORK/rlog.sh"
mkdir -p "$WORK/qvl/log"
echo vm1-log > "$WORK/qvl/log/vm1.log"
echo secret > "$WORK/qvl/secret.log"
mkdir -p "$WORK/qvl/log/a"
echo a-log > "$WORK/qvl/log/a/b.log"
for v in vm1 ../secret a/b "" -n; do
	env -i PATH="$WORK/bin" "$SH" -c '
		LOG_DIR=$1
		json_init() { :; }; json_dump() { :; }; json_add_string() { printf "%s=%s|" "$1" "$2"; }
		tail() { shift 2; cat "$1"; }
		. "$0"; readlog "$2" 5' "$WORK/rlog.sh" "$WORK/qvl/log" "$v"
	echo
done > "$WORK/out" 2>&1
ok "logs sent" "$(tr '\n' '#' < "$WORK/out")" "log=vm1-log|#log=|#log=|#log=|#log=|#"

# luci.qemu-vms find_free_port picks a random port for the ttyd console
# and tries again while netstat lists it. The tries seeded awk each time
# with the time in seconds, so within a second every try got the busy
# port again and no console opened. netstat is a stub listing the port
# the first call gave as busy; the second call runs right after it.
new_case qemu-vms-free-port
extract luci/applications/luci-app-qemu-vms/root/usr/libexec/rpcd/luci.qemu-vms '^find_free_port' '^}$' > "$WORK/ffp.sh"
printf '%s\n' '#!/bin/sh' 'cat "$BUSY" 2> /dev/null' > "$WORK/bin/netstat"
chmod 755 "$WORK/bin/netstat"
env -i PATH="$WORK/bin" BUSY="$WORK/busy" "$SH" -c '
	. "$0"
	p=$(find_free_port)
	echo "tcp 0 0 0.0.0.0:$p 0.0.0.0:* LISTEN" > "$BUSY"
	q=$(find_free_port) || q=none
	[ "$q" = "$p" ] && q=same
	echo "$q"' "$WORK/ffp.sh" > "$WORK/out" 2>&1
rm -f "$WORK/bin/netstat"
ok "a free port when the first is busy" "$(grep -c '^8[0-9][0-9][0-9]$\|^9[0-9][0-9][0-9]$' "$WORK/out")" 1

# luci.qemu-vms start and restart: start_vm starts an enabled VM only and
# returns 0 for a disabled one, so the call answered success for a VM that
# never started. It now answers an error for a disabled or unknown VM; no
# name still starts every enabled VM. The shipped script runs as rpcd runs
# it (method on argv, JSON on stdin) with jshn, functions.sh, the init
# script, ubus, kill and sleep as stand-ins.
new_case qemu-vms-start-disabled
mkdir -p "$WORK/qvr/run" "$WORK/qvr/log"
cat > "$WORK/qvr/jshn.sh" << 'END'
json_load() { JIN=$1; }
json_get_var() { eval "$1=\$(printf '%s' \"\$JIN\" | sed -n 's/.*\"$2\": *\"\([^\"]*\)\".*/\1/p')"; }
json_init() { :; }
json_add_boolean() { printf '%s=%s|' "$1" "$2"; }
json_add_string() { printf '%s=%s|' "$1" "$2"; }
json_dump() { echo; }
END
cat > "$WORK/qvr/functions.sh" << 'END'
config_load() { :; }
config_get_bool() { case "$2" in *[!A-Za-z0-9_]*|'') eval "$1=\$4" ;; *) eval "$1=\${QV_EN_$2:-\$4}" ;; esac; }
config_get() { :; }
ubus() { echo "ubus $*" >> "$STUB_LOG"; }
kill() { echo "kill $*" >> "$STUB_LOG"; }
sleep() { :; }
END
printf '%s\n' '#!/bin/sh' 'echo "init $*" >> "$STUB_LOG"' > "$WORK/qvr/init"
chmod 755 "$WORK/qvr/init"
sed -e "s#/usr/share/libubox/jshn.sh#$WORK/qvr/jshn.sh#" -e "s#/lib/functions.sh#$WORK/qvr/functions.sh#" \
	-e "s#^STATUS_DIR=.*#STATUS_DIR=$WORK/qvr/run#" -e "s#^LOG_DIR=.*#LOG_DIR=$WORK/qvr/log#" -e "s#/etc/init.d/qemu-vms#$WORK/qvr/init#g" \
	"$TOP/luci/applications/luci-app-qemu-vms/root/usr/libexec/rpcd/luci.qemu-vms" > "$WORK/qvr/rpcd"
qv() { : > "$WORK/log"; printf '%s\n' "$2" | env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" QV_EN_vm1=1 QV_EN_vm2=0 "$SH" "$WORK/qvr/rpcd" call "$1" 2>&1; tr '\n' '#' < "$WORK/log"; }
ok "start of an enabled VM" "$(qv start '{"vm_name":"vm1"}')" "success=1|
init start vm1#"
ok "start of a disabled VM" "$(qv start '{"vm_name":"vm2"}')" "success=0|error=VM 'vm2' is not enabled|"
ok "start of an unknown VM" "$(qv start '{"vm_name":"x;y"}')" "success=0|error=VM 'x;y' is not enabled|"
ok "start without a name" "$(qv start '{}')" "success=1|
init start #"
ok "restart of a disabled VM" "$(qv restart '{"vm_name":"vm2"}')" "success=0|error=VM 'vm2' is not enabled|
ubus call service delete {\"name\":\"qemu-vms\",\"instance\":\"qemu-vm2\"}#"

# luci.qemu-vms list_cpus offers CPU names only: QEMU 11 opens the list
# with "Available CPUs:" (it became the choice "Available"); release_pci
# and release_usb answer the init script's status (they always answered
# success). Same stand-ins; the init stand-in exits QV_INIT_RC.
new_case qemu-vms-rpcd-status
printf '%s\n' '#!/bin/sh' 'printf "Available CPUs:\n  486                   (alias configured by machine type)\n  Broadwell-v1\n\nRecognized CPUID flags:\n  fpu\n"' > "$WORK/qvr/qemu"
printf '%s\n' '#!/bin/sh' 'echo "init $*" >> "$STUB_LOG"' 'exit ${QV_INIT_RC:-0}' > "$WORK/qvr/init"
chmod 755 "$WORK/qvr/qemu" "$WORK/qvr/init"
printf '%s\n' 'json_add_array() { :; }' 'json_close_array() { :; }' >> "$WORK/qvr/jshn.sh"
sed "s#/usr/bin/qemu-system-x86_64#$WORK/qvr/qemu#g" "$WORK/qvr/rpcd" > "$WORK/qvr/rpcd2"
qv2() { printf '%s\n' "$2" | env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" QV_INIT_RC="$3" "$SH" "$WORK/qvr/rpcd2" call "$1" 2>&1 | tr '\n' '#'; }
ok "list_cpus" "$(qv2 list_cpus '{}' 0)" "=486|=Broadwell-v1|#"
ok "release_pci failed|done" "$(qv2 release_pci '{"section_name":"wifi_example"}' 1)|$(qv2 release_pci '{"section_name":"wifi_example"}' 0)" "success=0|#|success=1|#"
ok "release_usb failed|done" "$(qv2 release_usb '{"section_name":"usb_example"}' 1)|$(qv2 release_usb '{"section_name":"usb_example"}' 0)" "success=0|#|success=1|#"

# luci-app-rtorrent: rtorrent (root) takes XML-RPC on a 0600 Unix socket
# (scgi_local under umask 077), not on TCP 127.0.0.1:5000 where any local
# user could send execute commands; LuCI connects with luasocket unix and
# falls back to the TCP port for an /etc/rtorrent.conf kept from before
new_case rtorrent-scgi-unix
RTC="$TOP/luci/applications/luci-app-rtorrent/root/etc/rtorrent.conf"
ok "rtorrent.conf socket" "$(grep -c '^scgi_port' "$RTC")|$(sed -n '/^system.umask.set = 0077$/{n;p;}' "$RTC")" "0|scgi_local = /var/run/rtorrent.sock"
ok "stale socket removed before bind" "$(sed -n '/^execute.nothrow = rm,-f,\/var\/run\/rtorrent.sock$/{n;p;}' "$RTC")" "system.umask.set = 0077"
if [ -n "$LUA" ]; then
	mkdir -p "$WORK/lua/socket" "$WORK/lua/xmlrpc"
	cp "$TOP/luci/applications/luci-app-rtorrent/root/usr/lib/lua/xmlrpc/scgi.lua" "$WORK/lua/xmlrpc/scgi.lua"
	cp "$TOP/luci/applications/luci-app-rtorrent/root/usr/lib/lua/rtorrent.lua" "$WORK/lua/rtorrent.lua"
	cat > "$WORK/lua/socket.lua" << 'EOS'
local M = {}
function M.connect(a, p) io.write("tcp " .. a .. ":" .. tostring(p) .. "\n"); return nil end
function M.skip(n, ...) return select(n + 1, ...) end
return M
EOS
	cat > "$WORK/lua/socket/unix.lua" << 'EOS'
local up = os.getenv("UNIX_UP") == "1"
local s = {}
function s:connect(path) io.write("unix " .. path .. "\n"); return up and 1 or nil end
function s:close() end
function s:send() end
function s:receive() return nil, "closed" end
return { stream = function() return setmetatable({}, { __index = s }) end }
EOS
	printf '%s\n' 'return { clEncode = function() return "" end, clDecode = function(b) return true, b end }' > "$WORK/lua/xmlrpc.lua"
	rt() { UNIX_UP=$1 LUA_PATH="$WORK/lua/?.lua" "$LUA" -e 'local r = require "rtorrent"; pcall(r.call, "system.pid")' 2>&1 | tr '\n' ' '; }
	ok "unix socket first, TCP fallback" "$(rt 0)" "unix /var/run/rtorrent.sock tcp localhost:5000 "
	ok "no TCP when the socket answers" "$(rt 1)" "unix /var/run/rtorrent.sock "
else
	echo "SKIP rtorrent-scgi-unix lua part: no lua interpreter"
fi

# opera-proxy installs a prebuilt release binary: every architecture with a
# release asset has its own PKG_HASH, and no PKG_HASH:=skip is left
new_case opera-proxy-hash
OPM="$TOP/packages/net/opera-proxy/Makefile"
ok "per-arch hashes" "$(awk '/GOARCH_SUFFIX:=[a-z0-9]+$/ { a = $0; sub(/.*:=/, "", a) } /PKG_HASH:=[0-9a-f]{64}$/ && a { printf "%s ", a; a = "" }' "$OPM")|$(grep -c 'PKG_HASH:=skip' "$OPM")" "mips mipsle mips64 mips64le arm64 arm amd64 386 |0"

# opera-proxy: the "args" option is split into one argument per word (as
# one argument "-a x -b y" was a single unknown flag), without globbing
new_case opera-proxy-args
extract packages/net/opera-proxy/files/opera-proxy.init '^start_service[(][)]' '^}' > "$WORK/op.sh"
mkdir -p "$WORK/opdir"; : > "$WORK/opdir/-x-glob"
(cd "$WORK/opdir" && env -i PATH="$WORK/bin" "$SH" -c '
	config_load() { :; }
	config_get() { case $3 in args) eval "$1=\"-api-proxy http://192.0.2.7:3128 -x*\"" ;; *) eval "$1=\$4" ;; esac; }
	config_get_bool() { eval "$1=0"; }
	procd_open_instance() { :; }; procd_close_instance() { :; }; procd_set_param() { :; }
	procd_append_param() { shift; for a; do printf "[%s]" "$a"; done; }
	. "$0"; start_service' "$WORK/op.sh") > "$WORK/out" 2>&1
ok "argv" "$(cat "$WORK/out")" "[-country][EU][-bind-address][127.0.0.1:18080][-verbosity][20][-timeout][10s][-api-proxy][http://192.0.2.7:3128][-x*]"
# uci commit opera-proxy reloads the service (there was no reload trigger,
# so a change waited for a manual restart); reload is the procd default
# (start), not a stop and start
env -i PATH="$WORK/bin" "$SH" -c '
	service_triggers() { :; }; reload_service() { echo "default reload"; }
	procd_add_reload_trigger() { echo "trigger $*"; }
	. "$0"; service_triggers; reload_service' "$TOP/packages/net/opera-proxy/files/opera-proxy.init" > "$WORK/out" 2>&1
ok "reload trigger|reload" "$(cat "$WORK/out" | tr '\n' '|')" "trigger opera-proxy|default reload|"

# accel-ppp: every Config.in switch the Makefile reads is in
# PKG_CONFIG_DEPENDS, so changing one rebuilds the package (a stale build
# kept the old binary while install used the new switch); so are the kmod
# package switches that pick the ipoe and vlan-mon driver builds
new_case accel-ppp-config-depends
AM="$TOP/packages/net/accel-ppp/Makefile"
ok "switches read but not in PKG_CONFIG_DEPENDS" "$(for c in $(grep -o 'CONFIG_ACCEL_PPP_[A-Z_0-9]*' "$AM" | sort -u) \
	$(grep -o 'CONFIG_PACKAGE_kmod-$(PKG_NAME)-[a-z-]*' "$AM" | sed 's/[$](PKG_NAME)/accel-ppp/' | sort -u); do
	awk -v c="$c" '/^PKG_CONFIG_DEPENDS:=/ { on = 1 } on { for (i = 1; i <= NF; i++) if ($i == c) f = 1 } on && !/\\$/ { on = 0 } END { exit !f }' "$AM" || printf '%s ' "$c"; done)" ""

# n2n: the git source is pinned to a commit with a mirror hash (it tracked
# the dev branch with PKG_MIRROR_HASH:=skip, so every build could differ)
new_case n2n-pinned
ok "commit pin and mirror hash" "$(grep -c '^PKG_SOURCE_VERSION:=[0-9a-f]\{40\}$' "$TOP/packages/net/n2n/Makefile")|$(grep -c '^PKG_MIRROR_HASH:=[0-9a-f]\{64\}$' "$TOP/packages/net/n2n/Makefile")" "1|1"

# qemu-vms: the shipped example VMs were enabled (started at boot with
# images that do not exist) and vm_example named pci_passthrough 'wifi_ap'
# as an option: no such section, and config_list_foreach skips options
new_case qemu-vms-example-config
QC="$TOP/packages/utils/qemu-vms/root/etc/config/qemu-vms"
ok "example VMs enabled" "$(grep -c "option enabled '1'" "$QC")" "0"
ok "passthrough lists name sections" "$(awk -F"'" '$1 ~ /^config pci-passthrough / { pci[$2] = 1 } $1 ~ /^config usb-passthrough / { usb[$2] = 1 }
	$1 ~ /^[ \t]*(option|list) (pci|usb)_passthrough / { split($1, w, " "); t = w[2] == "pci_passthrough" ? "pci" : "usb"; r[++n] = w[1] " " t " " $2 }
	END { for (i = 1; i <= n; i++) { split(r[i], x, " "); okd = x[1] == "list" && (x[2] == "pci" ? x[3] in pci : x[3] in usb); printf "%s ", okd ? "ok" : r[i] } }' "$QC")" "ok ok "

# maxminddb-dump-country -d (patches/0003, the patched tool is not built
# here): xt_geoip and nft_geoip binary-search each country file, so its
# ranges must be sorted and must not overlap; CSV lines were written in
# input order. The added sort/merge code runs on country files written in
# CSV order.
new_case geoip-sort-ranges
if [ -n "$CC" ]; then
	{
		printf '%s\n' '#include <stdio.h>' '#include <stdlib.h>' '#include <string.h>' '#include <errno.h>' '#include <stdint.h>' '#include <arpa/inet.h>'
		printf '%s\n' '#define AZNUM 26' 'FILE *CFD4[AZNUM*AZNUM], *CFD6[AZNUM*AZNUM]; int32_t CCN4[AZNUM*AZNUM], CCN6[AZNUM*AZNUM];' 'char output_dir[256];'
		printf '%s\n' 'static char cc[4]; char *idx2country(int fd) { cc[0] = fd / AZNUM + 65; cc[1] = fd % AZNUM + 65; cc[2] = 0; return cc; }'
		patch_added packages/net/maxminddb-dump-country/patches/0003-geoip-sort-and-merge-the-ranges-of-d-CSV-output.patch xt_geoip_build_maxmind.c |
			awk '/^static size_t range_len;/ { on = 1 } on { print } on && /^static int dbip_sort_files\(/ { last = 1 } last && /^}/ { exit }'
		cat << 'EOC'
static void put(FILE **files, int32_t *counts, int c, int af, const char *a, const char *b)
{
	unsigned char s[16], e[16]; size_t l = af == AF_INET ? 4 : 16; char p[300];
	if (!files[c]) { snprintf(p, sizeof(p), "%s%s.iv%c", output_dir, idx2country(c), af == AF_INET ? '4' : '6'); files[c] = fopen(p, "wb"); }
	inet_pton(af, a, s); inet_pton(af, b, e); fwrite(s, l, 1, files[c]); fwrite(e, l, 1, files[c]); counts[c]++;
}
int main(int argc, char **argv)
{
	int z = 25 * AZNUM + 25, y = 25 * AZNUM + 24;
	snprintf(output_dir, sizeof(output_dir), "%s/", argv[1]);
	put(CFD4, CCN4, z, AF_INET, "203.0.113.128", "203.0.113.255");
	put(CFD4, CCN4, z, AF_INET, "198.51.100.0", "198.51.100.255");
	put(CFD4, CCN4, z, AF_INET, "203.0.113.0", "203.0.113.127");
	put(CFD4, CCN4, z, AF_INET, "198.51.100.16", "198.51.100.31");
	put(CFD4, CCN4, z, AF_INET, "192.0.2.0", "192.0.2.255");
	put(CFD6, CCN6, z, AF_INET6, "2001:db8:1::", "2001:db8:1:ffff:ffff:ffff:ffff:ffff");
	put(CFD6, CCN6, z, AF_INET6, "2001:db8::", "2001:db8:ffff:ffff:ffff:ffff:ffff:ffff");
	put(CFD4, CCN4, y, AF_INET, "255.255.255.0", "255.255.255.255");
	put(CFD4, CCN4, y, AF_INET, "255.255.0.0", "255.255.255.255");
	return dbip_sort_files() || argc < 2;
}
EOC
	} > "$WORK/geosort.c"
	mkdir -p "$WORK/geo"
	"$CC" -o "$WORK/geosort" "$WORK/geosort.c" > "$WORK/err" 2>&1 && "$WORK/geosort" "$WORK/geo" > "$WORK/out" 2>&1
	ok "ZZ.iv4 sorted and merged" "$(hexdump -v -e '1/1 "%02x"' "$WORK/geo/ZZ.iv4" 2> /dev/null)" "c0000200c00002ffc6336400c63364ffcb007100cb0071ff"
	ok "ZZ.iv6 merged" "$(hexdump -v -e '1/1 "%02x"' "$WORK/geo/ZZ.iv6" 2> /dev/null)" "20010db800000000000000000000000020010db8ffffffffffffffffffffffff"
	ok "ZY.iv4 range up to the last address" "$(hexdump -v -e '1/1 "%02x"' "$WORK/geo/ZY.iv4" 2> /dev/null)" "ffff0000ffffffff"
else
	echo "SKIP geoip-sort-ranges: no C compiler"
fi

# LuCI CSS: a hex colour has 3, 4, 6 or 8 digits; the browser drops a
# declaration with any other count (teleofis a:hover had 7)
new_case css-hex-colors
ok "invalid hex colours" "$(find "$TOP/luci" -name '*.css' | sort | while IFS= read -r f; do
	awk -v f="${f#$TOP/}" '/:/ && !/[{]$/ { v = substr($0, index($0, ":") + 1); while (match(v, /#[0-9A-Fa-f]+/)) { n = RLENGTH - 1; c = substr(v, RSTART + RLENGTH, 1); if (c !~ /[0-9A-Za-z_-]/ && n != 3 && n != 4 && n != 6 && n != 8) printf "%s:%d ", f, NR; v = substr(v, RSTART + RLENGTH) } }' "$f"
done)" ""

# LuCI CSS: no text a browser drops (merona had "!mportant", a
# declaration without a property, "rgba(255,, 255, 0.2)" and a selector
# that swallowed its "{", which also dropped the next rule;
# tests/lib/css-check.js)
if command -v node > /dev/null 2>&1; then
	new_case css-syntax
	ok "CSS text a browser drops" "$(find "$TOP/luci" -name '*.css' | sort | xargs node "$TOP/tests/lib/css-check.js" | sed "s#$TOP/##g")" ""
else
	echo "SKIP css-syntax: no node"
fi

# LuCI themes: each url() of a stylesheet names a file of the theme or the
# spinner luci-base ships (icons/loading.svg; routerich asked for a
# loading.gif luci-base does not have, so its spinners showed nothing)
new_case theme-css-urls
ok "url() without a file" "$(find "$TOP/luci/themes" -name '*.css' | sort | while IFS= read -r f; do
	h=${f%%/htdocs/*}/htdocs
	grep -on 'url([^)]*)' "$f" | grep -v 'data:' | while IFS= read -r m; do
		u=${m#*:url(}; u=${u%)}; u=$(printf '%s' "$u" | tr -d "\"'"); u=${u%%[?#]*}
		case $u in /*) p=$h$u ;; *) p=${f%/*}/$u ;; esac
		p=$(printf '%s\n' "$p" | sed -e ':a' -e 's#/[^/]*/\.\./#/#' -e 'ta')
		case $p in
		"$h"/luci-static/resources/*) [ "${p#"$h"/luci-static/resources/}" = icons/loading.svg ] ;;
		*) [ -f "$p" ] ;;
		esac || printf '%s:%s: %s\n' "${f#$TOP/}" "${m%%:*}" "$u"
	done
done)" ""

# LuCI themes: a theme that registers luci.themes.<Name> in uci-defaults
# removes it again in postrm (the Design list of System kept offering a
# removed theme)
new_case themes-postrm
ok "themes without postrm cleanup" "$(for d in "$TOP"/luci/themes/*; do
	for n in $(cat "$d"/root/etc/uci-defaults/* 2> /dev/null | sed -n 's/.*set luci\.themes\.\([A-Za-z0-9_]*\)=.*/\1/p'); do
		awk '/^define Package\/[^ ]*\/postrm$/ { on = 1 } on && /^endef$/ { on = 0 } on { print }' "$d/Makefile" | grep -q "uci -q delete luci\.themes\.$n\$" || printf '%s ' "$n"
	done
done)" ""

# LuCI templates: character references end with ";" (lightblue and merona
# footers had "&nbsp" followed by text)
new_case html-entities
ok "references without ;" "$(find "$TOP/luci" -name '*.htm' -o -name '*.ut' | sort | while IFS= read -r f; do
	grep -noE '&(nbsp|copy|amp|lt|gt|quot)([^a-z;]|$)' "$f" | sed "s#^#${f#"$TOP"/}:#"
done)" ""
ok "templates checked" "$(find "$TOP/luci" -name '*.htm' | grep -c footer)" 5

# qmbimat (patches/0003, not compiled here): the lengths in a modem reply
# stay inside the received message. The read loop checks each header and
# MessageLength against the bytes read (a MessageLength of 0 looped
# forever), InformationBufferLength is clamped to the message, and the
# DEVICE_SERVICES parser bounds the service count, offsets/sizes and the
# CID count by the InformationBuffer.
new_case qmbimat-lengths
QP=packages/utils/qmbimat/patches/0003-keep-modem-lengths-inside-the-message.patch
patch_added $QP src/mbim_ctx.c > "$WORK/qctx"
patch_added $QP src/mbim_protocol.c > "$WORK/qprot"
ok "read loop bounds" "$(grep -c 'if (msg_len < sizeof(MBIM_MESSAGE_HEADER) || msg_len > (size_t)nreads)' "$WORK/qctx")|$(grep -c 'if (nreads < (ssize_t)sizeof(MBIM_MESSAGE_HEADER))' "$WORK/qctx")" "1|1"
ok "InformationBufferLength clamped" "$(grep -c 'pDone->InformationBufferLength = htole32(avail);' "$WORK/qctx")" "1"
ok "FUNCTION_ERROR reply to a command fails it" "$(grep -c 'if (is_expected && req_type == MBIM_COMMAND_MSG && resp_type != MBIM_COMMAND_DONE)' "$WORK/qctx")" "1"
ok "service and CID counts bounded" "$(grep -c 'svc_count = svc_max;' "$WORK/qprot")|$(grep -c 'cid_count = cid_max;' "$WORK/qprot")|$(grep -c 'if (offset > info_len || size > info_len - offset ||' "$WORK/qprot")" "1|1|1"

# n2n: configure runs with the OpenWrt target arguments (a bare
# ./configure probed the build host: "checking for gcc... gcc", "cross
# compiling... no"); the SDK build log shows the configure lines
new_case n2n-configure-target
awk '/^define Build\/Configure$/ { on = 1; next } on && /^endef/ { exit } on' "$TOP/packages/net/n2n/Makefile" > "$WORK/n2ncfg"
ok "Build/Configure: default call|bare configure" "$(grep -c '^	\$(call Build/Configure/Default)$' "$WORK/n2ncfg")|$(grep -c '\./configure' "$WORK/n2ncfg")" "1|0"

# every config switch of a package (in its Config.in or in a
# Package/<name>/config section of its Makefile) that the Makefile reads is
# in its PKG_CONFIG_DEPENDS, so changing it rebuilds the package (3proxy
# kept the binary built with the old SSL choice, bmx280 the one without
# the USB backend)
new_case config-in-depends
ok "switches read but not in PKG_CONFIG_DEPENDS" "$(cd "$TOP" && for m in packages/*/*/Makefile luci/*/*/Makefile; do
	[ -f "$m" ] || continue
	c=${m%/Makefile}/Config.in
	for s in $({ [ ! -f "$c" ] || cat "$c"; awk '/^define Package\/[^ ]*\/config$/ { on = 1; next } on && /^endef/ { on = 0 } on' "$m"; } |
		sed -n 's/^[[:space:]]*config[[:space:]]\{1,\}\([A-Za-z0-9_]\{1,\}\).*/\1/p'); do
		grep -q "CONFIG_$s\([^A-Za-z0-9_]\|\$\)" "$m" || continue
		awk -v c="CONFIG_$s" '/^PKG_CONFIG_DEPENDS[:+]?=/ { on = 1 } on { for (i = 1; i <= NF; i++) if ($i == c) f = 1 } on && !/\\$/ { on = 0 } END { exit !f }' "$m" || printf '%s ' "$m:CONFIG_$s"
	done
done)" ""

# torrserver: the build runs no "go clean -cache" (it emptied the build
# host's own Go cache, GOCACHE is not set here) and no "go mod tidy" (it
# rewrote the pinned go.mod/go.sum at build time)
new_case torrserver-go-build
awk '/^define Build\/Compile$/ { on = 1; next } on && /^endef/ { exit } on' "$TOP/packages/net/torrserver/Makefile" > "$WORK/tscomp"
ok "go clean|go mod tidy|go build" "$(grep -c 'GO_HOST) clean' "$WORK/tscomp")|$(grep -c 'GO_HOST) mod tidy' "$WORK/tscomp")|$(grep -c 'GO_HOST) build' "$WORK/tscomp")" "0|0|1"

# torrserver: GOARM follows the FPU in CONFIG_CPU_TYPE (none 5, vfp/vfpv2 6,
# else 7) as lang/golang does; it was 7 on every ARM board except bcm53xx
# and kirkwood, so an ARMv6 vfp CPU got ARMv7 instructions
new_case torrserver-goarm
if command -v make > /dev/null 2>&1; then
	{
		printf 'empty:=\nspace:=$(empty) $(empty)\nqstrip=$(strip $(subst ",,$(1)))\n'
		awk '/^TS_GOARM_FPU:=/ { on = 1 } on { print } on && /^endif/ { exit }' "$TOP/packages/net/torrserver/Makefile"
		printf 'all:\n\t@echo $(TS_GOARM)\n'
	} > "$WORK/tsarm.mk"
	ta=""
	for c in '"arm926ej-s"' '"arm1176jzf-s+vfp"' '"cortex-a9"' '"cortex-a9+vfpv3-d16"' '"cortex-a7+neon-vfpv4"'; do
		ta="$ta$(make -s -f "$WORK/tsarm.mk" CONFIG_CPU_TYPE="$c" 2> /dev/null) "
	done
	ok "GOARM per CPU_TYPE" "$ta" "5 6 5 7 7 "
else
	echo "SKIP torrserver-goarm: no make"
fi
ok "GOARM uses TS_GOARM" "$(grep -c 'GOARM=$(TS_GOARM))' "$WORK/tscomp")" 1

# luci-app-mmconfig mmconfig get_mm_config: the stored bands and the
# modem's current bands are compared as sets (sorted the same way on both
# sides); in a different order they counted as changed, so every run set
# the bands again and restarted the modem interface
new_case mmconfig-bands-order
mkdir -p "$WORK/binmb"
p=$(command -v sort) && ln -s "$p" "$WORK/binmb/sort"
sed -n '/^sort_bands()/,/^}/p; /^get_mm_config()/,/^}/p' "$TOP/luci/applications/luci-app-mmconfig/root/usr/share/modeminfo/mmconfig" > "$WORK/mmb.sh"
mm_bands() { # STORED_BANDS CURRENT_BANDS(lines)
	: > "$WORK/log"
	env -i PATH="$WORK/binmb:$WORK/bin" STUB_LOG="$WORK/log" B="$1" CB="$2" "$SH" -c '
		config_get() { case "$3" in device) v=/sys/devices/example/usb1/1-1 ;; bands) v=$B ;; preffer) v=4g ;; esac; eval "$1=\$v"; }
		mmcli() { [ "$1" = -J ] || echo "mmcli $*" >> "$STUB_LOG"; }
		jsonfilter() { case "$2" in *current-bands*) printf "%s\n" $CB ;; *supported-bands*) printf "%s\n" $CB ;; *) echo 4g ;; esac; }
		uci() { :; }; ifstatus() { :; }; ifup() { echo "ifup $*" >> "$STUB_LOG"; }; sleep() { :; }
		. "$0"; get_mm_config modem1' "$WORK/mmb.sh" > /dev/null 2>&1
	grep -c -e '--set-current-bands' -e '^ifup' "$WORK/log"
}
ok "same bands, other order: nothing set" "$(mm_bands 'eutran-1 eutran-20 eutran-3' 'eutran-3 eutran-20 eutran-1')" 0
ok "other bands: set" "$(mm_bands 'eutran-1 eutran-3' 'eutran-3 eutran-20 eutran-1')" 1

# luci-app-mmconfig mmconfig get_mm_config: after a band change only the
# interfaces whose option device is the modem's whole path are restarted (a
# grep for the path also matched 1-1.2 and any other option holding it)
new_case mmconfig-iface
mm_iface() { # NETWORK_SHOW(lines)
	: > "$WORK/log"
	env -i PATH="$WORK/binmb:$WORK/bin" STUB_LOG="$WORK/log" NET="$1" "$SH" -c '
		config_get() { case "$3" in device) v=/sys/devices/example/usb1/1-1 ;; bands) v=eutran-1 ;; preffer) v=4g ;; esac; eval "$1=\$v"; }
		mmcli() { :; }
		jsonfilter() { case "$2" in *bands*) echo eutran-3 ;; *up*) cat ;; *) echo 4g ;; esac; }
		uci() { printf "%s\n" "$NET"; }; ifstatus() { echo true; }; ifup() { echo "ifup $*" >> "$STUB_LOG"; }; sleep() { :; }
		. "$0"; get_mm_config modem1' "$WORK/mmb.sh" > /dev/null 2>&1
	tr '\n' '|' < "$WORK/log"
}
ok "exact device only" "$(mm_iface "network.wwan=interface
network.wwan.proto='modemmanager'
network.wwan.device='/sys/devices/example/usb1/1-1'
network.wwan2=interface
network.wwan2.device='/sys/devices/example/usb1/1-1.2'
network.note=interface
network.note.description='/sys/devices/example/usb1/1-1'")" "ifup wwan|"
ok "two interfaces on the modem" "$(mm_iface "network.wwan=interface
network.wwan.device='/sys/devices/example/usb1/1-1'
network.wwan6=interface
network.wwan6.device='/sys/devices/example/usb1/1-1'")" "ifup wwan|ifup wwan6|"
ok "no interface" "$(mm_iface "network.lan=interface
network.lan.device='br-lan'")" ""

# luci-app-mmconfig init check_modems: "No modems were found" from mmcli -L
# is not a modem (its "No" made a section with an empty device), and a new
# section gets a name no section has (the name was the last "uci show" line
# plus one, so with modem2 listed before modem1 the new modem overwrote
# modem2's device). mmcli and jsonfilter are stubs, uci is tests/stubs/uci.
new_case mmconfig-check-modems
mkdir -p "$WORK/binmm"
cat > "$WORK/binmm/mmcli" << 'EOS'
#!/bin/sh
[ "$1" = -L ] && { printf '%s\n' "$MM_LIST"; exit 0; }
case "$2" in
*/Modem/*) printf '/sys/devices/example/usb1/1-%s\n' "${2##*/}" ;;
*) echo "error: invalid modem string '$2'" >&2; exit 1 ;;
esac
EOS
printf '#!/bin/sh\ncat\n' > "$WORK/binmm/jsonfilter"
chmod 755 "$WORK/binmm/mmcli" "$WORK/binmm/jsonfilter"
extract luci/applications/luci-app-mmconfig/root/etc/init.d/mmconfig '^check_modems\(\)' '^}' > "$WORK/code"
mm_run() { # MM_LIST
	env -i PATH="$WORK/binmm:$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" MM_LIST="$1" \
		"$SH" -c '. "$1"; check_modems' sh "$WORK/code" > /dev/null 2>&1
}
mm_run 'No modems were found'
ok "no modems: config" "$(tr '\n' '|' < "$WORK/uci")" ""
cat > "$WORK/uci" << 'EOS'
mmconfig.modem2=modem
mmconfig.modem2.device=/sys/devices/example/usb1/1-2
mmconfig.modem1=modem
mmconfig.modem1.device=/sys/devices/example/usb1/1-1
EOS
mm_run '    /org/freedesktop/ModemManager1/Modem/3 [Example] Modem'
ok "new modem: config" "$(tr '\n' '|' < "$WORK/uci")" "mmconfig.modem2=modem|mmconfig.modem2.device=/sys/devices/example/usb1/1-2|mmconfig.modem1=modem|mmconfig.modem1.device=/sys/devices/example/usb1/1-1|mmconfig.modem3=modem|mmconfig.modem3.device=/sys/devices/example/usb1/1-3|"
# a modem on 1-1 is new when only 1-1.2 has a section (uci show quotes values)
printf '%s\n' "mmconfig.modem1=modem" "mmconfig.modem1.device='/sys/devices/example/usb1/1-1.2'" > "$WORK/uci"
mm_run '    /org/freedesktop/ModemManager1/Modem/1 [Example] Modem'
ok "device that is a prefix of another" "$(grep -c '^mmconfig.modem2.device=/sys/devices/example/usb1/1-1$' "$WORK/uci")" 1
# it commits only mmconfig (a bare "uci commit" committed every config's
# pending changes)
ok "commits" "$(grep '^uci commit' "$WORK/log" | sort -u | tr '\n' '|')" "uci commit mmconfig|"

# luci-proto-hev2socks h2s.js: the form offers no Unix socket mode; h2s.sh
# refuses use_socket (UNIX_SOCKET_UNSUPPORTED, hev-socks5-tunnel takes an
# IPv4/IPv6 socks5.address only), and server and port show without it
new_case h2s-ui-no-socket
H2SJS=$TOP/luci/protocols/luci-proto-hev2socks/htdocs/luci-static/resources/protocol/h2s.js
ok "backend refuses use_socket" "$(grep -c 'proto_notify_error "$interface" UNIX_SOCKET_UNSUPPORTED' "$TOP/luci/protocols/luci-proto-hev2socks/root/lib/netifd/proto/h2s.sh")" 1
ok "use_socket and socket options|use_socket depends" "$(grep -c -E "form\.[A-Za-z]+, '(use_socket|socket)'" "$H2SJS")|$(grep -c "depends('use_socket'" "$H2SJS")" "0|0"

# telegrambot /wol: wol.sh needs an interface and a MAC address; one word
# (the "/wol <mac_address>" the help text showed) ran etherwake with the
# MAC as interface, because the usage check needed both words missing.
# etherwake is a stub (the plugin calls it by absolute path).
new_case telegrambot-wol
mkdir -p "$WORK/binwol"
printf '#!/bin/sh\necho "etherwake $*" >> "$STUB_LOG"\n' > "$WORK/binwol/etherwake"
chmod 755 "$WORK/binwol/etherwake"
sed "s#/usr/bin/etherwake#$WORK/binwol/etherwake#" \
	"$TOP/packages/net/telegrambot/root/usr/lib/telegrambot/plugins/wol.sh" > "$WORK/wol.sh"
env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" "$SH" "$WORK/wol.sh" 02:00:00:00:00:01 > "$WORK/out" 2>&1
ok "one word: usage|etherwake calls" "$(grep -c 'Usage' "$WORK/out")|$(cat "$WORK/log")" "1|"
: > "$WORK/log"
env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" "$SH" "$WORK/wol.sh" br-lan 02:00:00:00:00:01 > "$WORK/out" 2>&1
ok "interface and MAC" "$(cat "$WORK/log")" "etherwake -D -i br-lan 02:00:00:00:00:01"
ok "help text names the interface" "$(grep -c '^\*/wol <interface> <mac_address>\* ' "$TOP/packages/net/telegrambot/root/usr/lib/telegrambot/telegrambot")" 1

# teleproxy on i386: the whole program was built with -march=pentium4
# -mssse3 -msse4.2 -mpclmul over the target's CPU, so generic code used
# SSSE3/SSE4 on CPUs without them; only the cpuid-checked CRC code may
new_case teleproxy-i386-flags
grep '^+' "$TOP/packages/net/teleproxy/patches/0007-i386-sse-support.patch" > "$WORK/tp7"
ok "fixed CPU flags|target -march|CRC objects only" "$(grep -c -e '-msse4' -e '-march=pentium4' "$WORK/tp7")|$(grep -c 'filter -march=% -mtune=%,$(CFLAGS)' "$WORK/tp7")|$(grep -c '^+${OBJ}/src/common/crc32.o ${OBJ}/src/common/crc32c.o: CFLAGS += -mssse3 -mpclmul$' "$WORK/tp7")" "0|1|1"

# asterisk-chan-quectel: the source repository has CRLF files and
# "* text eol=lf" in .gitattributes, so a git clone shows changed files and
# the checkout of the pinned commit is refused; with a mirror hash the SDK
# fetches the GitHub archive instead (without one it does not try)
new_case asterisk-chan-quectel-source
ok "commit pin and mirror hash" "$(grep -c '^PKG_SOURCE_VERSION:=[0-9a-f]\{40\}$' "$TOP/packages/telephony/asterisk-chan-quectel/Makefile")|$(grep -c '^PKG_MIRROR_HASH:=[0-9a-f]\{64\}$' "$TOP/packages/telephony/asterisk-chan-quectel/Makefile")" "1|1"
# apk refuses a package version with "-" ("2.1-20220526-r1": package
# version is invalid), so no package was made
ok "PKG_VERSION valid for apk" "$(grep -c '^PKG_VERSION:=[0-9][0-9.]*$' "$TOP/packages/telephony/asterisk-chan-quectel/Makefile")" 1
# -I$(CHAN_quectel_AST_HEADERS) of a variable nothing sets gave a bare
# "-I", which took the next compiler flag (-Wno-old-style-declaration) as
# an include directory
ok "include of an unset variable" "$(grep -c 'CHAN_quectel_AST_HEADERS' "$TOP/packages/telephony/asterisk-chan-quectel/Makefile")" 0

# asterisk-chan-quectel: GCC 14 and newer stop at at_response.c:1722
# (char buffer passed as const uint16_t *); the patch backports the cast of
# upstream commit 3d45c7f
new_case asterisk-chan-quectel-gcc14
ok "cast added" "$(cat "$TOP"/packages/telephony/asterisk-chan-quectel/patches/*.patch | grep -c '^+.*res = ucs2_to_utf8((const uint16_t\*)cusd, ')" 1

# a Build/* define before "include $(INCLUDE_DIR)/package.mk" is replaced
# by package.mk (Build/Prepare=$(call Build/Prepare/Default,)), so it never
# runs (asterisk-chan-quectel copied a src/ dir that does not exist)
new_case makefile-build-define-order
ok "Build/ defines before package.mk" "$(cd "$TOP" && for m in packages/*/*/Makefile luci/*/*/Makefile; do tr -d '\r' < "$m" | awk -v m="$m" '/^include \$\(INCLUDE_DIR\)\/package\.mk/ { exit } /^define Build\// { printf "%s ", m }'; done)" ""

# maxminddb-dump-country -d (patches/0001-0003): the range check of a
# start_ip,end_ip line set end_family = family and then tested
# end_family != family, a test that is never true; inet_pton(family, ...)
# already rejects an end address of the other family
new_case geoip-range-check
GP=packages/net/maxminddb-dump-country/patches
ok "dead end_family lines" "$(cat "$TOP"/$GP/*.patch | grep -c '^+.*end_family')" "0"
ok "range order check" "$(patch_added $GP/0002-geoip-accept-ip-prefix-country-lines-in-d-CSV-input.patch xt_geoip_build_maxmind.c | grep -c '^ *if(memcmp(start, end, family == AF_INET ? 4 : 16) > 0) {$')" "1"

# kernel module packages: NOSTDINC_FLAGS set in a package Makefile reaches
# kbuild only on the KERNEL_MAKE line (crypto-hw-eip93-mt7621 set it and
# never passed it)
new_case kmod-nostdinc-passed
ok "NOSTDINC_FLAGS set but not passed" "$(grep -l '^NOSTDINC_FLAGS' "$TOP"/packages/*/*/Makefile | while IFS= read -r m; do
	grep -q 'NOSTDINC_FLAGS="$(NOSTDINC_FLAGS)"' "$m" || printf '%s ' "${m#$TOP/}"
done)" ""

# package sources: a source file is pinned by a sha256 PKG_HASH; the SDK
# only warns on the deprecated MD5 pin (mrtg had PKG_MD5SUM)
new_case source-hash-sha256
ok "MD5 source pins" "$(grep -l -E '^PKG_(MIRROR_)?MD5SUM' "$TOP"/packages/*/*/Makefile "$TOP"/luci/*/*/Makefile 2> /dev/null | sed "s|^$TOP/||" | tr '\n' ' ')" ""

# package sources: fetched over https (mrtg and ethstatus used plain
# http URLs)
new_case source-url-https
ok "plain http or git source URLs" "$(grep -n -E '^PKG_SOURCE_URL[:?]?=.*(http|git)://' "$TOP"/packages/*/*/Makefile "$TOP"/luci/*/*/Makefile 2> /dev/null | sed "s|^$TOP/||; s|:.*||" | tr '\n' ' ')" ""

# luci-theme-routerich menu: the li of an active menu entry without a
# submenu got the class "null active" (slideClass was null for it). The
# main menu is rendered in node with stand-ins (skipped without node).
# luci-app-mwan3-ledhelper-nft led.js: the mwan3 interfaces offered are
# read from /etc/config/mwan3; a section name in double quotes or without
# quotes (both valid uci syntax) was not found
new_case mwan3-led-interfaces
if command -v node > /dev/null 2>&1; then
	ok "interfaces" "$(node -e '
		const src = require("fs").readFileSync(process.argv[1], "utf8");
		const conf = "config globals \x27globals\x27\nconfig interface \x27wan\x27\n\toption enabled \x271\x27\nconfig interface \"wanb\"\nconfig  interface\twan6\nconfig member \x27wan_m1\x27\n";
		const deps = { view: { extend: o => o }, form: {}, fs: { read: () => Promise.resolve(conf) }, rpc: { declare: () => () => Promise.resolve({}) }, uci: {}, ui: {}, _: s => s, E: () => ({}) };
		const v = new Function(...Object.keys(deps), src)(...Object.values(deps));
		v.load().then(d => console.log(d[1].join("|")));
	' "$TOP/luci/applications/luci-app-mwan3-ledhelper-nft/htdocs/luci-static/resources/view/mwan3/network/led.js")" "wan|wanb|wan6"
else
	echo "SKIP mwan3-led-interfaces: no node"
fi

new_case routerich-menu-class
if command -v node > /dev/null 2>&1; then
	ok "li classes" "$(node -e '
		const src = require("fs").readFileSync(process.argv[1], "utf8");
		const E = (tag, attrs) => ({ attrs: attrs || {}, children: [], classList: { add() {} }, appendChild(c) { this.children.push(c); } });
		const document = { querySelector: () => ({ appendChild() {}, style: {} }) };
		const tree = { name: "admin", children: {
			status: { title: "Status", children: { overview: { title: "Overview" } } },
			network: { title: "Network" }, system: { title: "System" } } };
		const ui = { createHandlerFn: () => null, menu: { getChildren: n => Object.keys(n.children || {}).map(k => Object.assign({ name: k }, n.children[k])) } };
		const L = { env: { dispatchpath: [ "admin", "network" ] }, url: (...a) => a.join("/") };
		const menu = new Function("baseclass", "ui", "E", "L", "_", "document", src)({ extend: o => o }, ui, E, L, s => s, document);
		console.log(menu.renderMainMenu(tree, "admin", 0).children.map(li => li.attrs.class).join("|"));
	' "$TOP/luci/themes/luci-theme-routerich/htdocs/luci-static/resources/menu-routerich.js")" "slide|active|"
else
	echo "SKIP routerich-menu-class: no node"
fi

# luci-theme-routerich icons: the web app manifest that header.htm and
# header_login.htm link named /android-icon-*.png at the web root (not
# shipped; only icon/android-icon-192x192.png is), and icon/browserconfig.xml
# (tiles that are not shipped either) was linked from no template. Every
# manifest icon resolves, relative to the manifest, to a shipped file;
# browserconfig.xml is shipped only with a msapplication-config link.
new_case routerich-icons
RI=luci/themes/luci-theme-routerich
ok "manifest icons not shipped" "$(sed -n 's/.*"src": *"\(.*\)".*/\1/p' "$TOP/$RI/htdocs/luci-static/routerich/icon/manifest.json" | sed 's#\\/#/#g' | while IFS= read -r s; do
	case "$s" in /*) f=$TOP/$RI/htdocs$s ;; *) f=$TOP/$RI/htdocs/luci-static/routerich/icon/$s ;; esac
	[ -f "$f" ] || printf '%s ' "$s"
done)" ""
ok "unlinked browserconfig.xml" "$([ -f "$TOP/$RI/htdocs/luci-static/routerich/icon/browserconfig.xml" ] && ! grep -rqs msapplication-config "$TOP/$RI/luasrc" && echo shipped)" ""

# luci-theme-routerich: js/polyfill.min.js is an empty function
# ("(function(undefined) {}).call(...)"), still fetched and run by every
# page header; it is removed with its script tag.
new_case routerich-polyfill
RI=luci/themes/luci-theme-routerich
ok "polyfill shipped|loaded" "$([ -f "$TOP/$RI/htdocs/luci-static/routerich/js/polyfill.min.js" ] && echo 1 || echo 0)|$(grep -rc 'polyfill' "$TOP/$RI/luasrc" | awk -F: '{ n += $NF } END { print n }')" "0|0"

# LuCI themes: luci-base header.ut includes the theme header and then loads
# luci.js itself (and runs "L = new LuCI(...)"); the routerich header loaded
# luci.js a second time (another URL, so another download and run). No
# theme header loads luci.js.
new_case themes-luci-js-once
ok "theme headers loading luci.js" "$(find "$TOP/luci/themes" -name 'header*.htm' -o -name 'header*.ut' | sort | while IFS= read -r f; do
	grep -q '/luci\.js' "$f" && printf '%s ' "${f#"$TOP"/}"
done)" ""

# tun2socks t2s.sh: "socket" is a boolean, an unchecked one is "0"; the
# test [ "$socket" ] took "0" as set, so a socks5 interface with
# socket '0' and a proxy address was marked failed and unavailable (with a
# sockpath it went to the socket instead of the address)
new_case tun2socks-socket-flag
sed -e "s#/var/run/#$WORK/t2srun/#g" -e '/^\. \/lib\//d' -e '/^\. \.\.\/netifd-proto.sh/d' -e '/^init_proto /d' \
	"$TOP/packages/net/tun2socks/root/lib/netifd/proto/t2s.sh" > "$WORK/t2s-sock.sh"
mkdir -p "$WORK/t2srun"
t2s_sock() { # SOCKET SOCKPATH
	: > "$WORK/log"
	env -i PATH="$WORK/bin" STUB_LOG="$WORK/log" T2S_host=198.51.100.7:1080 T2S_proxy=socks5 \
		T2S_socket="$1" T2S_sockpath="$2" T2S_ip_manual=1 "$SH" -c '
		INCLUDE_ONLY=1
		json_get_vars() { for v; do eval "$v=\${T2S_$v-}"; done; }
		json_get_values() { :; }
		for f in proto_init_update proto_add_data proto_close_data proto_set_keep proto_send_update \
			proto_add_ipv4_address proto_add_ipv4_route proto_kill_command ip; do
			eval "$f() { :; }"
		done
		proto_notify_error() { echo "error $*" >> "$STUB_LOG"; }
		proto_set_available() { echo "available $*" >> "$STUB_LOG"; }
		proto_run_command() {
			prev=
			for a in "$@"; do
				[ "$prev" = --config ] && sed "s/^/yaml /" "$a" >> "$STUB_LOG"
				prev=$a
			done
		}
		. "$0"; proto_t2s_setup t2s0' "$WORK/t2s-sock.sh" > /dev/null 2>&1
}
t2s_sock 0 ""
ok "socket 0: errors|proxy" "$(grep -c -e '^error ' -e '^available ' "$WORK/log")|$(grep '^yaml ' "$WORK/log")" '0|yaml proxy: "socks5://198.51.100.7:1080"'
t2s_sock 0 /var/run/example.sock
ok "socket 0 with sockpath: proxy" "$(grep '^yaml ' "$WORK/log")" 'yaml proxy: "socks5://198.51.100.7:1080"'
t2s_sock 1 /var/run/example.sock
ok "socket 1: proxy" "$(grep '^yaml ' "$WORK/log")" 'yaml proxy: "socks5:///var/run/example.sock"'
t2s_sock 1 ""
ok "socket 1 without sockpath: errors" "$(grep -c -e '^error t2s0 CONFIGURE_FAILED$' -e '^available t2s0 0$' "$WORK/log")" 2
# a configuration error ends the setup: tun2socks is not started with the
# proxy address instead of the missing socket, or without a proxy
ok "socket 1 without sockpath: not started" "$(grep -c '^yaml ' "$WORK/log")" 0

# tun2socks t2s.sh getaddr: for a network prefix longer than /24 the /30 was
# the network address plus up to 2^(32-prefix) - 1 blocks of 4, so it left
# the network (198.51.100.0/28 gave up to .60/30). rand() is replaced by a
# fixed value in a wrapper awk to get the lowest and the highest choice.
new_case tun2socks-getaddr-prefix
sed -n '/^getaddr() {$/,/^}$/p' "$TOP/packages/net/tun2socks/root/lib/netifd/proto/t2s.sh" > "$WORK/getaddr.sh"
mkdir -p "$WORK/binr"
cat > "$WORK/binr/awk" << 'END'
#!/bin/sh
n=$#
for a; do
	case "$a" in *'rand()'*) a=$(printf '%s\n' "$a" | sed "s/\([^s]\)rand()/\1$RAND/g") ;; esac
	set -- "$@" "$a"
done
shift $n
exec "$REAL_AWK" "$@"
END
chmod 755 "$WORK/binr/awk"
t2s_net() { # RAND NETWORK
	env -i PATH="$WORK/binr:$WORK/bin" RAND="$1" REAL_AWK="$WORK/bin/awk" "$SH" -c '. "$0"; getaddr "$1"' "$WORK/getaddr.sh" "$2" | sed -n 's/^GENIPNET=//p'
}
ok "/28 lowest|highest" "$(t2s_net 0 198.51.100.0/28)|$(t2s_net 0.999 198.51.100.0/28)" "198.51.100.0/30|198.51.100.12/30"
ok "/26 lowest|highest" "$(t2s_net 0 198.51.100.64/26)|$(t2s_net 0.999 198.51.100.64/26)" "198.51.100.64/30|198.51.100.124/30"
ok "/30|/32" "$(t2s_net 0.999 198.51.100.8/30)|$(t2s_net 0.999 198.51.100.9/32)" "198.51.100.8/30|198.51.100.8/30"
ok "/24 highest" "$(t2s_net 0.999 198.51.100.0/24)" "198.51.100.252/30"

# tun2socks t2s.sh getaddr: awk srand() seeds with the current second, so
# t2s interfaces set up in the same second got the same random /30 (and
# routes); the seed comes from /dev/urandom. 8 calls in a row on a /24
# (64 choices) give at least 3 different /30s.
new_case tun2socks-getaddr-seed
sed -n '/^getaddr() {$/,/^}$/p' "$TOP/packages/net/tun2socks/root/lib/netifd/proto/t2s.sh" > "$WORK/getaddr-seed.sh"
ok "different /30s of 8 calls >= 3" "$(env -i PATH="$WORK/bin" "$SH" -c '. "$0"; for i in 1 2 3 4 5 6 7 8; do getaddr 198.51.100.0/24; done' "$WORK/getaddr-seed.sh" | grep '^GENIPNET=' | sort -u | awk 'END { print (NR >= 3) }')" 1

# teleproxy-config-refresh.sh: the SOCKS proxy without credentials went to
# curl as socks://, which curl takes as SOCKS4 (teleproxy itself and the
# proxy with credentials use SOCKS5); a SOCKS5-only proxy refused the
# downloads. Uses teleproxy_refresh and the stub curl of teleproxy-refresh.
new_case teleproxy-refresh-socks5
echo 'teleproxy.default.socks=192.0.2.10:1080' >> "$WORK/uci"
rm -f "$WORK/log.curlrc"
teleproxy_refresh ok
ok "proxy without credentials" "$(sort -u "$WORK/log.curlrc" 2> /dev/null)" 'proxy = "socks5://192.0.2.10:1080"'

# teleproxy on x86: patch 0007 builds for the target CPU but always adds
# -mssse3 -mpclmul to the CRC objects, and their generic functions then use
# SSE registers; the x86 legacy and geode subtargets have CPUs without SSE2
# (OpenWrt x86/generic needs a Pentium 4), so the package is not offered there
new_case teleproxy-x86-subtargets
ok "DEPENDS excludes legacy|geode" "$(tr -d '\r' < "$TOP/packages/net/teleproxy/Makefile" | awk '/^  DEPENDS:=/ { d = $0 } END { print (d ~ /@!TARGET_x86_legacy/) "|" (d ~ /@!TARGET_x86_geode/) }')" "1|1"

# package versions: apk takes no "-" inside a version (it starts the
# -rN release), so "make package" fails for such a package
# (ndpi-netfilter had 2026.03.30-flow_info-4~<rev>)
new_case pkg-version-apk
ok "PKG_VERSION with a hyphen" "$(for m in "$TOP"/packages/*/*/Makefile "$TOP"/luci/*/*/Makefile; do
	tr -d '\r' < "$m" | awk -v m="${m#$TOP/}" '/^PKG_VERSION:?=/ && index(substr($0, index($0, "=") + 1), "-") { printf "%s ", m }'
done)" ""

# teleproxy on x86_64: upstream builds the whole program with -march=core2
# -mssse3 -mpclmul, so generic code (generate_public_key, obfs2_parse_header
# and others) used SSSE3 on x86-64 CPUs without it; patches/0008 builds for
# the target CPU and gives the cpuid-checked CRC objects -mssse3 -mpclmul
new_case teleproxy-x86_64-flags
TP8="$TOP/packages/net/teleproxy/patches/0008-x86_64-target-cpu.patch"
ok "core2 line removed|target -march|CRC objects only" "$(grep -c '^-CFLAGS := $(COMMON_CFLAGS) -mpclmul -march=core2 -mfpmath=sse -mssse3 $(BITNESS_FLAGS)$' "$TP8" 2> /dev/null)|$(grep -c '^+CFLAGS := $(COMMON_CFLAGS) $(filter -march=% -mtune=%,$(CFLAGS)) $(BITNESS_FLAGS)$' "$TP8" 2> /dev/null)|$(grep -c '^+${OBJ}/src/common/crc32.o ${OBJ}/src/common/crc32c.o: CFLAGS += -mssse3 -mpclmul$' "$TP8" 2> /dev/null)" "1|1|1"

# libbrotli: staged in the default include and library paths, it was
# found by the configure of curl (feeds/packages, its default variant has
# no --without-brotli), which then linked libbrotlidec without depending
# on it and failed with "missing dependencies"; libbrotli is staged under
# usr/lib/libbrotli and vless-core-cli, its user, looks there
new_case libbrotli-private-staging
LB="$TOP/packages/libs/libbrotli/Makefile"
ok "InstallDev targets outside usr/lib/libbrotli" "$(awk '/^define Build\/InstallDev$/ { on = 1; next } on && /^endef$/ { on = 0 } on' "$LB" | grep -o '\$(1)/usr/[^ ]*' | grep -v '^\$(1)/usr/lib/libbrotli/' | tr '\n' ' ')" ""
ok "vless-core-cli include|library|rpath-link" "$(grep -c -e '-I$(STAGING_DIR)/usr/lib/libbrotli/include' -e '-L$(STAGING_DIR)/usr/lib/libbrotli/lib' -e '-Wl,-rpath-link=$(STAGING_DIR)/usr/lib/libbrotli/lib' "$TOP/packages/net/vless-core-cli/Makefile")" 3

echo "other script tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
