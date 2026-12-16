#!/bin/sh
# Offline checks for this feed. Run from anywhere:
#   sh tests/run.sh            host: syntax checks + parser tests
#   sh tests/run.sh --busybox  same shell checks and parser tests inside
#                              digtvbg.com:6000/home/alpine:latest (busybox ash/awk), no network
# Syntax checks: sh -n / bash -n by shebang (init.d, uci-defaults and
# hotplug.d files and the sourced modeminfo vendor scripts count as sh),
# node --check for .js, JSON.parse for .json, luac -p for Lua when available.
# With node, tests/luci-*.js also render luci-app-modeminfo/smstools3/qemu-vms views,
# the luci-app-telegrambot enable flag, the luci-app-cellled signal rows,
# the luci-app-pingcontrol enable flag,
# luci-app-wizzard device strings,
# the luci-app-mmconfig info panel and luci-app-ota changelog escaping,
# the luci-proto-openvpn option table (one widget per option) and form,
# Wi-Fi/DNS checks,
# and check that every LuCI ACL exec grant has a caller.
# Exit status is non-zero if any check fails.

set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
cd "$TOP" || exit 2
fail=0

note() {
	echo "$*"
}

# Print "interpreter<TAB>path" for every tracked file a syntax checker applies to.
classify() {
	while IFS= read -r f; do
		[ -f "$f" ] || continue
		case "$f" in
		*.js) printf 'node\t%s\n' "$f"; continue ;;
		*.json) printf 'json\t%s\n' "$f"; continue ;;
		*.lua) printf 'lua\t%s\n' "$f"; continue ;;
		esac
		line=$(head -c 128 "$f" | head -n 1 | tr -d '\r\000')
		case "$line" in
		'#!'*bash*) printf 'bash\t%s\n' "$f" ;;
		'#!'*/sh|'#!'*/sh' '*|'#!'*/ash|'#!'*/ash' '*) printf 'sh\t%s\n' "$f" ;;
		'#!'*lua*) printf 'lua\t%s\n' "$f" ;;
		'#!'*) ;;
		*)
			case "$f" in
			*/etc/init.d/*|*/etc/uci-defaults/*|*/etc/hotplug.d/*) printf 'sh\t%s\n' "$f" ;;
			packages/net/modeminfo/root/usr/share/modeminfo/scripts/*.*) ;;
			packages/net/modeminfo/root/usr/share/modeminfo/scripts/ch_to_band) ;;
			packages/net/modeminfo/root/usr/share/modeminfo/scripts/*) printf 'sh\t%s\n' "$f" ;;
			esac
			;;
		esac
	done
}

# check KIND COMMAND...: run COMMAND FILE for each file of KIND in $LIST
check() {
	kind=$1
	label=${LABEL:-$1}
	shift
	n=0
	bad=0
	for f in $(awk -F '\t' -v k="$kind" '$1 == k { print $2 }' "$LIST"); do
		n=$((n + 1))
		if ! out=$("$@" "$f" 2>&1 < /dev/null); then
			bad=$((bad + 1))
			echo "FAIL $label: $f"
			echo "$out" | sed 's/^/    /'
		fi
	done
	note "$label: $n files, $bad failed"
	[ "$bad" -eq 0 ] || fail=1
}

json_check() {
	node -e 'JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"))' "$1"
}

if [ "${1:-}" = "--busybox" ]; then
	command -v docker > /dev/null 2>&1 || { echo "docker not found"; exit 2; }
	scratch=$(mktemp -d) || exit 2
	git ls-files | classify > "$scratch/files"
	docker run --rm --network none -u "$(id -u):$(id -g)" -e TMPDIR=/scratch \
		-v "$TOP":/w:ro -v "$scratch":/scratch digtvbg.com:6000/home/alpine:latest \
		sh /w/tests/run.sh --inside-busybox /scratch/files
	rc=$?
	rm -rf "$scratch"
	exit $rc
fi

if [ "${1:-}" = "--inside-busybox" ]; then
	LIST=$2
	note "busybox: $(busybox 2>&1 | head -n 1)"
	check sh sh -n
	sh tests/modeminfo.sh || fail=1
	sh tests/scripts.sh || fail=1
	exit $fail
fi

command -v git > /dev/null 2>&1 || { echo "git not found"; exit 2; }
scratch=$(mktemp -d) || exit 2
trap 'rm -rf "$scratch"' EXIT INT TERM
LIST=$scratch/files
git ls-files | classify > "$LIST"

check sh sh -n
check bash bash -n
if command -v node > /dev/null 2>&1; then
	check node node --check
	check json json_check
	node tests/luci-modeminfo.js || fail=1
	node tests/luci-smstools3.js || fail=1
	node tests/luci-qemu-vms.js || fail=1
	node tests/luci-mmconfig.js || fail=1
	node tests/luci-ota.js || fail=1
	node tests/luci-telegrambot.js || fail=1
	node tests/luci-wizzard.js || fail=1
	node tests/luci-openvpn.js || fail=1
	node tests/luci-cellled.js || fail=1
	node tests/luci-pingcontrol.js || fail=1
	node tests/luci-acl.js || fail=1
else
	note "node: not available, .js and .json not checked"
fi
# Optional check: when installed, shellcheck guards against [ -n $var ]
# (SC2070, true for an empty $var) and break/continue outside a loop
# (SC2104, SC2105).
if command -v shellcheck > /dev/null 2>&1; then
	LABEL="shellcheck SC2070,SC2104,SC2105" check sh shellcheck -s sh -S error --include=SC2070,SC2104,SC2105
else
	note "shellcheck: not available, SC2070/SC2104/SC2105 not checked"
fi
LUAC=$(command -v luac5.1 || command -v luac || true)
if [ -n "$LUAC" ]; then
	check lua "$LUAC" -p
else
	note "lua: luac not available, .lua not checked"
fi
# Package Makefiles: "define Package.<name>/..." (dot) or "Package//<name>"
# is not a package section, so conffiles or install rules in it are
# silently ignored.
bad=$(git grep -n -E '^define Package(\.|//)' -- '*Makefile' || true)
note "Makefile package sections: $(printf '%s' "$bad" | grep -c .) misnamed"
[ -z "$bad" ] || { echo "$bad" | sed 's/^/FAIL /'; fail=1; }
sh tests/modeminfo.sh || fail=1
sh tests/scripts.sh || fail=1
exit $fail
