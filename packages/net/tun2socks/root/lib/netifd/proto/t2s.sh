#!/bin/sh

. /lib/functions.sh
. /lib/functions/network.sh
. ../netifd-proto.sh
init_proto "$@"

proto_t2s_init_config(){
	no_device=1
	available=1
	proto_config_add_string "network"
	proto_config_add_int "ip_manual"
	proto_config_add_array "ipaddr:list(string)"
	proto_config_add_array "gateway:list(string)"
	proto_config_add_string "host"
	proto_config_add_string "proxy"
	proto_config_add_string "encrypt"
	proto_config_add_string "loglevel"
	proto_config_add_string "obfs_host"
	proto_config_add_string "username"
	proto_config_add_string "password"
	proto_config_add_string "ssh_key"
	proto_config_add_string "ssh_passphrase"
	proto_config_add_string "opts"
	proto_config_add_string "sockpath"
	proto_config_add_int "mtu"
	proto_config_add_int "fwmark"
	proto_config_add_boolean "socket"
	proto_config_add_boolean "base64enc"
	proto_config_add_defaults
}

check_encrypt(){
	case $encrypt in
		"none"|\
		"table"|\
		"rc4"|\
		"rc4-md5"|\
		"aes-128-cfb"|\
		"aes-192-cfb"|\
		"aes-256-cfb"|\
		"aes-128-ctr"|\
		"aes-192-ctr"|\
		"aes-256-ctr"|\
		"aes-128-gcm"|\
		"aes-192-gcm"|\
		"aes-256-gcm"|\
		"camellia-128-cfb"|\
		"camellia-192-cfb"|\
		"camellia-256-cfb"|\
		"bf-cfb"|\
		"salsa20"|\
		"chacha20"|\
		"chacha20-ietf"|\
		"chacha20-ietf-poly1305"|\
		"xchacha20-ietf-poly1305")
				return 0
		;;
		*)
			proto_notify_error "$interface" WRONG_ENCRYPT_METHOD
			proto_set_available "$interface" 0
		;;
	esac
}

getaddr() {
	local network="${1:-10.0.0.0/8}"

	awk -v network="$network" -v seed="$(hexdump -n 4 -e '/4 "%u"' /dev/urandom)" '
	BEGIN {
		srand(seed)
		split(network, parts, "/")
		network_ip = parts[1]
		prefix = parts[2] == "" ? 24 : int(parts[2])

		split(network_ip, octets, ".")
		o1 = int(octets[1])
		o2 = int(octets[2])
		o3 = int(octets[3])
		o4 = int(octets[4])

		if (prefix <= 8) {
			r2 = int(rand() * 256)
		} else if (prefix <= 16) {
			bits = prefix - 8
			max = bits > 0 ? 2^(8 - bits) - 1 : 0
			r2 = o2 + int(rand() * (max + 1))
		} else {
			r2 = o2
		}

		if (prefix <= 16) {
			r3 = int(rand() * 256)
		} else if (prefix <= 24) {
			bits = prefix - 16
			max = bits > 0 ? 2^(8 - bits) - 1 : 0
			r3 = o3 + int(rand() * (max + 1))
		} else {
			r3 = o3
		}

		if (prefix <= 24) {
			base4 = int(rand() * 64) * 4
		} else {
			if (prefix > 30) prefix = 30
			base4 = and(o4, 256 - 2^(32 - prefix)) + int(rand() * 2^(30 - prefix)) * 4
		}

		net_ip = o1 "." r2 "." r3 "." base4
		gw_ip = o1 "." r2 "." r3 "." (base4 + 1)
		dev_ip = o1 "." r2 "." r3 "." (base4 + 2)

		print "GENIPADDR=" dev_ip
		print "GENIPMASK=255.255.255.252"
		print "GENIPNET=" net_ip "/30"
		print "GENIPGW=" gw_ip
	}
	'
}


# t2s_proxy_conf IFACE URL: write the proxy URL (it can hold a password) to a
# YAML file for tun2socks --config instead of the command line, where every
# local user can read it. tun2socks reads the file after its flags and lets
# it override them (main.go:52-58), "proxy" is the only key written. Mode
# 0600, written to a temp file in the same directory and renamed; prints the
# file name.
# Bytes of $1 as lowercase hex, one per line. hexdump is used because the
# default OpenWrt busybox has neither od nor base64.
t2s_hex() {
	printf '%s' "$1" | hexdump -v -e '/1 "%02x\n"'
}

# Percent-encode a URL user info part: tun2socks reads the proxy with Go
# url.Parse, which rejects user info with characters such as '"', '\' or
# '#' and ends it at '/' or '@'; unreserved characters stay as they are.
t2s_urlenc() {
	t2s_hex "$1" | awk '{
		d = (index("0123456789abcdef", substr($1, 1, 1)) - 1) * 16 + index("0123456789abcdef", substr($1, 2, 1)) - 1
		if ((d >= 48 && d <= 57) || (d >= 65 && d <= 90) || (d >= 97 && d <= 122) || d == 45 || d == 46 || d == 95 || d == 126)
			printf "%c", d
		else
			printf "%%%s", toupper($1)
	}'
}

# Unpadded URL-safe base64 of $1 (what tun2socks decodes for ss user info,
# base64.RawURLEncoding).
t2s_b64url() {
	t2s_hex "$1" | awk '
	BEGIN { a = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_" }
	{
		b[n++] = (index("0123456789abcdef", substr($1, 1, 1)) - 1) * 16 + index("0123456789abcdef", substr($1, 2, 1)) - 1
	}
	END {
		for (i = 0; i < n; i += 3) {
			v = b[i] * 65536 + (i + 1 < n ? b[i + 1] * 256 : 0) + (i + 2 < n ? b[i + 2] : 0)
			printf "%s%s", substr(a, int(v / 262144) % 64 + 1, 1), substr(a, int(v / 4096) % 64 + 1, 1)
			if (i + 1 < n) printf "%s", substr(a, int(v / 64) % 64 + 1, 1)
			if (i + 2 < n) printf "%s", substr(a, v % 64 + 1, 1)
		}
	}'
}

t2s_proxy_conf() {
	local conf="/var/run/t2s-$1.yaml" tmp
	case "$2" in
		*[[:cntrl:]]*) return 1 ;;
	esac
	tmp=$(umask 077; mktemp "$conf.XXXXXX") || return 1
	printf 'proxy: "%s"\n' "$(printf '%s' "$2" | sed 's/[\\"]/\\&/g')" > "$tmp" &&
		mv -f "$tmp" "$conf" || { rm -f "$tmp"; return 1; }
	echo "$conf"
}

proto_t2s_setup(){
	local interface="$1"
	local network ifname host proxy encrypt loglevel fwmark
	local ip_manual base64enc socket obfs_host port mtu ssh_key ssh_passphrase
	local username password opts sockpath $PROTO_DEFAULT_OPTIONS
	local ipaddr ipaddrs gateway gateways a g ad m src4 conf
	json_get_vars network ifname host proxy encrypt loglevel fwmark
	json_get_vars ip_manual base64enc socket obfs_host port mtu ssh_key ssh_passphrase
	json_get_vars username password opts sockpath $PROTO_DEFAULT_OPTIONS
	json_get_values ipaddrs ipaddr
	json_get_values gateways gateway
	ifname=$interface
	[ "$metric" = "" ] && metric="0"
	[ "$proxy" = "" ] && proxy=socks5
	[ "$loglevel" = "" ] && loglevel=error
	[ "$host" ] && {
		local u_user u_pass u_enc
		u_user=$(t2s_urlenc "$username"); u_pass=$(t2s_urlenc "$password"); u_enc=$(t2s_urlenc "$encrypt")
		case "$proxy" in
			http)
				# Proxy-Authorization Basic only with both (proxy/http/http.go)
				[ "$username" -a "$password" ] && {
					ARGS="--proxy ${proxy}://${u_user}:${u_pass}@${host}"
				} || {
					ARGS="--proxy ${proxy}://${host}"
				}
			;;
			socks4)
				[ "$username" ] && {
					ARGS="--proxy ${proxy}://${u_user}@${host}"
				} || {
					ARGS="--proxy ${proxy}://${host}"
				}
			;;
			socks5)
				[ "$username" -a "$password" ] && {
					ARGS="--proxy ${proxy}://${u_user}:${u_pass}@${host}"
				} || {
					ARGS="--proxy ${proxy}://${host}"
				}
			;;
			ss)
				#check_encrypt
				[ "$encrypt" -a "$password" ] && {
					[ "$base64enc" = "1" ] && {
						base64gen=$(t2s_b64url "${encrypt}:${password}")
						[ "$obfs_host" ] && {
							ARGS="--proxy ${proxy}://${base64gen}@${host}/?obfs=http;obfs-host=$obfs_host"
						} || {
							ARGS="--proxy ${proxy}://${base64gen}@${host}"
						}
					} || {
						[ "$obfs_host" ] && {
							ARGS="--proxy ${proxy}://${u_enc}:${u_pass}@${host}/?obfs=http;obfs-host=$obfs_host"
						} || {
							ARGS="--proxy ${proxy}://${u_enc}:${u_pass}@${host}"
						}
					}
				} || {
					proto_notify_error "$interface" CONFIGURE_FAILED
					proto_set_available "$interface" 0
					return 1
				}
			;;
			ssh)
				[ "$ssh_key" ] && {
					# tun2socks takes the ssh user only from the URL user
					# part; a host that holds user@ already is kept
					local u_host="$host"
					[ "$username" ] && case "$host" in *@*) ;; *) u_host="${u_user}@${host}" ;; esac
					# query values percent-encoded (tun2socks reads them with
					# url.Query); a blank no longer splits the URL
					[ "$ssh_passphrase" ] && {
						ARGS="--proxy ${proxy}://${u_host}?privateKeyFile=$(t2s_urlenc "$ssh_key")&passphrase=$(t2s_urlenc "$ssh_passphrase")"
					} || {
						ARGS="--proxy ${proxy}://${u_host}?privateKeyFile=$(t2s_urlenc "$ssh_key")"
					}
				} || {
					[ "$username" -a "$password" ] && {
						ARGS="--proxy ${proxy}://${u_user}:${u_pass}@${host}"
					} || {
						proto_notify_error "$interface" CONFIGURE_FAILED
						proto_set_available "$interface" 0
						return 1
					}
				}
			;;
			relay)
				[ "$username" -a "$password" ] && {
					ARGS="--proxy ${proxy}://${u_user}:${u_pass}@${host}/\<nodelay=false\>"
				} || {
					ARGS="--proxy ${proxy}://${host}/\<nodelay=false\>"
				}
			;;
		esac
	}

	case $proxy in
		direct|reject) ARGS="--proxy ${proxy}://" ;;
		socks5)
			[ "$socket" = 1 ] &&  {
				[ "$sockpath" ] && {
					ARGS="--proxy ${proxy}://${sockpath}"
				} || {
					proto_notify_error "$interface" CONFIGURE_FAILED
					proto_set_available "$interface" 0
					return 1
				}
			}
		;;
	esac

	[ "x${ARGS}" = "x" ] && {
		proto_notify_error "$interface" CONFIGURE_FAILED
		proto_set_available "$interface" 0
		return 1
	}

	case "$ARGS" in
		"--proxy "*)
			set -f
			set -- $ARGS
			set +f
			shift
			conf=$(t2s_proxy_conf "$interface" "$1") || {
				proto_notify_error "$interface" CONFIGURE_FAILED
				proto_set_available "$interface" 0
				return 1
			}
			shift
			ARGS="--config $conf $*"
			ARGS=${ARGS% }
		;;
	esac

	[ "$loglevel" ] && ARGS="$ARGS --loglevel $loglevel"
	[ "$fwmark" ] && ARGS="$ARGS --fwmark $fwmark"
	[ "$mtu" ] && ARGS="$ARGS --mtu $mtu"
	[ "$opts" ] && ARGS="$ARGS $opts"
	! [ "$ip_manual" = "1" ] && {
		eval $(getaddr $network)
		ipaddrs="$GENIPADDR/30"
		gateways=$GENIPGW
		echo "Assign $ipaddrs gw $gateways"
	}

	proto_init_update "$interface" 1
	proto_add_data
	proto_close_data
	ip tuntap add mode tun dev $interface
	proto_set_keep 1
	for a in $ipaddrs; do
		ad="${a%%/*}"
		m="${a#*/}"
		case "$a" in
			*:*)
				[ "$m" = "$a" ] && m=128
				proto_add_ipv6_address "$ad" "$m"
			;;
			*)
				[ "$m" = "$a" ] && m=32
				proto_add_ipv4_address "$ad" "$m"
				[ "$src4" ] || src4=$ad
			;;
		esac
	done
	for g in $gateways; do
		case "$g" in
			*:*) proto_add_ipv6_route "::" 0 "$g" ;;
			*) proto_add_ipv4_route "0.0.0.0" 0 "$g" "$src4" ;;
		esac
	done
	proto_add_data
	proto_close_data
	proto_send_update "$interface"
	proto_run_command "$interface" /usr/sbin/tun2socks \
		--device "$interface" $ARGS
}

proto_t2s_teardown(){
	local interface="$1"
	proto_kill_command "$interface"
	rm -f "/var/run/t2s-$interface.yaml"
	ip tuntap del mode tun dev $interface
}

[ -n "$INCLUDE_ONLY" ] || add_protocol t2s
