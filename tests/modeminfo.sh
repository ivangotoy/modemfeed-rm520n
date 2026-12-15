#!/bin/sh
# Parser tests for packages/net/modeminfo.
# Made-up AT responses (tests/fixtures/modeminfo) are fed to the real scripts.
# The scripts run with PATH limited to tests/stubs plus a few text tools, so
# no serial port, uci config, modem or network is touched.
# Usage: sh tests/modeminfo.sh   (exit status 1 on any failure)

set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
FIX=$TOP/tests/fixtures/modeminfo
SH=$(command -v sh)
WORK=$(mktemp -d) || exit 2
trap 'rm -rf "$WORK"' EXIT INT TERM
pass=0
fail=0
CASE=

# Install a relocated copy of the package: absolute /usr/share/modeminfo,
# /sys/class/tty and /dev/tty* paths point into $WORK, /usr/bin/qminfo is a
# stub that logs its call; nothing else is changed.
cp -R "$TOP/packages/net/modeminfo/root" "$WORK/root"
for f in "$WORK/root/usr/share/modeminfo/modeminfo" "$WORK/root/usr/share/modeminfo/scripts/modeminfo"; do
	sed -e "s#/usr/share/modeminfo#$WORK/root/usr/share/modeminfo#g" \
		-e "s#/sys/class/tty/#$WORK/sys/#g" -e "s#/dev/tty#$WORK/devfs/tty#g" \
		-e "s#/usr/bin/qminfo#$WORK/bin/qminfo#g" \
		"$f" > "$WORK/relocated" && cat "$WORK/relocated" > "$f"
done

mkdir "$WORK/bin"
cp "$TOP"/tests/stubs/* "$WORK/bin/"
printf '#!/bin/sh\necho "qminfo $*" >> "$STUB_LOG"\n' > "$WORK/bin/qminfo"
chmod 755 "$WORK/bin/qminfo"
for t in awk cat cut grep head ls mv od rm sed sort tail tr wc xargs; do
	p=$(command -v "$t") || continue
	case "$p" in /*) ln -s "$p" "$WORK/bin/$t" ;; esac
done

new_case() {
	CASE=$1
	rm -rf "$WORK/sys" "$WORK/dev" "$WORK/devfs" "$WORK/at"
	mkdir -p "$WORK/sys" "$WORK/dev" "$WORK/devfs" "$WORK/at"
	: > "$WORK/uci"
	: > "$WORK/log"
}

uci_add() {
	echo "$1" >> "$WORK/uci"
}

# add_port PORT VIDPID FIXTURE: a serial port node ($WORK/devfs/PORT). VIDPID ""
# leaves it without sysfs ids, FIXTURE "" makes it answer nothing.
add_port() {
	: > "$WORK/devfs/$1"
	[ -z "$3" ] || cp "$FIX/$3" "$WORK/at/$1"
	mkdir -p "$WORK/sys/$1" "$WORK/dev/$1/if/tty"
	[ -n "$2" ] || return 0
	echo "${2%????}" > "$WORK/dev/$1/idVendor"
	echo "${2#????}" > "$WORK/dev/$1/idProduct"
	case "$1" in
	ttyACM*) ln -s "$WORK/dev/$1/if" "$WORK/sys/$1/device" ;;
	*) ln -s "$WORK/dev/$1/if/tty" "$WORK/sys/$1/device" ;;
	esac
}

# add_modem INDEX PORT VIDPID FIXTURE: uci section with device=PORT, see add_port.
add_modem() {
	uci_add "modeminfo.@modeminfo[$1]=modeminfo"
	uci_add "modeminfo.@modeminfo[$1].device=$WORK/devfs/$2"
	add_port "$2" "$3" "$4"
}

# run_modeminfo: with STDIN_CLOSED=1 the script runs with fd 0 closed (as
# cgi-io leaves it when /dev/null cannot be opened, main.c:853-855)
run_modeminfo() {
	if [ "${STDIN_CLOSED:-}" = 1 ]; then
		env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" AT_FIXTURES="$WORK/at" STUB_LOG="$WORK/log" \
			"$SH" "$WORK/root/usr/share/modeminfo/modeminfo" > "$WORK/out" 2> "$WORK/err" <&-
	else
		env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" AT_FIXTURES="$WORK/at" STUB_LOG="$WORK/log" \
			"$SH" "$WORK/root/usr/share/modeminfo/modeminfo" > "$WORK/out" 2> "$WORK/err"
	fi
	rc=$?
	ok "exit status" "$rc" 0
	if command -v node > /dev/null 2>&1; then
		node -e 'JSON.parse(require("fs").readFileSync(0, "utf8"))' < "$WORK/out" 2> /dev/null
		ok "output is valid JSON" "$?" 0
	fi
}

ok() {
	if [ "$2" = "$3" ]; then
		pass=$((pass + 1))
	else
		fail=$((fail + 1))
		echo "FAIL $CASE: $1: expected '$3', got '$2'"
	fi
}

# val N KEY: value of KEY for the Nth modem in the last output
val() {
	awk -v n="$1" -v k="\"$2\":" '$1 == k && ++c == n {
		v = $0; sub(/^[^:]*: "/, "", v); sub(/",?[ \t\r]*$/, "", v); print v; exit }' "$WORK/out"
}

# expect N KEY=VALUE...
expect() {
	n=$1
	shift
	for kv in "$@"; do
		ok "modem $n ${kv%%=*}" "$(val "$n" "${kv%%=*}")" "${kv#*=}"
	done
}

new_case quectel-rm520n-endc
add_modem 0 ttyUSB2 2c7c0801 quectel-rm520n-endc.txt
run_modeminfo
expect 1 "device=Quectel RM520N-GL" "cops=Example Mobile" "mode=LTE+NR" "reg=1" \
	"csq_per=70" "csq_col=green" "rssi=-65" "sinr=4" "rsrp=-95" "rsrq=-10" \
	"lac=1A2B" "cid=ABC12F" "arfcn=1300" "pci=123" "bwdl=5" "lteca=2" \
	"enbid=43969" "cell=47" "scc=+7+78" "bwca=140" "chiptemp=31" \
	"firmware=RM520NGLAAR01A01M4G" "iccid=89001010000000000019" \
	"imsi=001010123456789" "imei=490154203237518" "distance="
# the NR leg of EN-DC: "NR5G-NSA",<MCC>,<MNC>,<PCID>,<RSRP>,<SINR>,<RSRQ>,
# <ARFCN>,<band>,<NR_DL_bandwidth>,<scs> (Quectel RG520N&RG525F&RG5x0F&RM5x0N
# Series AT Commands Manual V1.1, 5.20; NR SINR in dB), also printed without
# a blank after "+QENG:" as in the manual's examples
expect 1 "nr_rsrp=-90" "nr_sinr=20" "nr_rsrq=-11" "nr_arfcn=627264" "nr_band=78" "nr_pci=456"
new_case quectel-rm520n-endc-noblank
add_modem 0 ttyUSB2 2c7c0801 quectel-rm520n-endc-noblank.txt
run_modeminfo
expect 1 "mode=LTE+NR" "rsrp=-95" "nr_rsrp=-90" "nr_sinr=20" "nr_rsrq=-11" "nr_arfcn=627264" \
	"nr_band=78" "nr_pci=456"
# EN-DC without NR resources: the short NSA line holds invalid values
# (65535, -32768) only; the NR keys stay empty, the LTE values stay
new_case quectel-rm520n-endc-nonr
add_modem 0 ttyUSB2 2c7c0801 quectel-rm520n-endc-nonr.txt
run_modeminfo
expect 1 "mode=LTE+NR" "rsrp=-95" "sinr=4" "nr_rsrp=" "nr_sinr=" "nr_rsrq=" "nr_arfcn=" \
	"nr_band=" "nr_pci="

new_case quectel-rm520n-lte
add_modem 0 ttyUSB2 2c7c0801 quectel-rm520n-lte.txt
run_modeminfo
expect 1 "device=Quectel RM520N-GL" "mode=LTE" "csq_per=58" "rssi=-67" "sinr=-4" \
	"rsrp=-97" "rsrq=-11" "lac=1A2B" "cid=ABC12F" "arfcn=1300" "pci=123" \
	"bwdl=5" "lteca=0" "enbid=43969" "cell=47" "scc=" "bwca=" "chiptemp=30"

# LTE <SINR> of AT+QENG is a raw value X, SINR = X/5*10 - 20 dB (Quectel
# RG520N&RG525F&RG5x0F&RM5x0N Series AT Commands Manual V1.0.0, 5.20,
# range -20 to 30 dB); the endc and lte cases above give X = 12 and 8.
# A field without a number ("-") is passed through unchanged.
new_case quectel-rm520n-lte-nosinr
add_modem 0 ttyUSB2 2c7c0801 quectel-rm520n-lte-nosinr.txt
run_modeminfo
expect 1 "mode=LTE" "sinr=-" "rsrp=-97" "enbid=43969"

# The 2X - 20 conversion is defined for the RG520N/RG525F/RG5x0F/RM5x0N
# family only; the EC2x&EG9x&EG2x-G&EM05 Series AT Commands Manual V2.0
# (6.17 AT+QENG) gives <sinr> in dB, so EC25 stays unconverted.
new_case quectel-ec25-lte
add_modem 0 ttyUSB2 2c7c0125 quectel-ec25-lte.txt
run_modeminfo
expect 1 "device=Quectel EC25" "mode=LTE" "sinr=8" "rsrp=-97"

# EC200U/EG912U/EG915U report the AT+QENG LTE <SINR> raw, Y = X/2 - 23.5 dB
# (EC200U&EG91xU Series QuecCell Application Note V1.3, 2.3.1).
new_case quectel-ec200u-lte
add_modem 0 ttyUSB2 2c7c0901 quectel-ec200u-lte.txt
run_modeminfo
expect 1 "device=Quectel EC200U" "mode=LTE" "sinr=0" "rsrp=-97"
new_case quectel-eg915u-lte
add_modem 0 ttyUSB2 2c7c0901 quectel-eg915u-lte.txt
run_modeminfo
expect 1 "device=Quectel EG915U" "mode=LTE" "sinr=6.5" "rsrp=-97"
new_case quectel-eg912u-lte
add_modem 0 ttyUSB2 2c7c0901 quectel-eg912u-lte.txt
run_modeminfo
expect 1 "device=Quectel EG912U" "mode=LTE" "sinr=12" "rsrp=-97"
# EP06/EG06/EM06 report it raw in 1/5 dB, Y = X/5 - 20 (EP06&EG06&EM06 AT
# Commands Manual V1.0, 6.11); EM060K is another model and stays unconverted.
new_case quectel-ep06-lte
add_modem 0 ttyUSB2 2c7c0306 quectel-ep06-lte.txt
run_modeminfo
expect 1 "device=Quectel EP06" "mode=LTE" "sinr=5" "rsrp=-97"
new_case quectel-em06-lte
add_modem 0 ttyUSB2 2c7c0306 quectel-em06-lte.txt
run_modeminfo
expect 1 "device=Quectel EM06-E" "mode=LTE" "sinr=30" "rsrp=-97"
new_case quectel-em060k-lte
add_modem 0 ttyUSB2 2c7c0306 quectel-em060k-lte.txt
run_modeminfo
expect 1 "device=Quectel EM060K" "mode=LTE" "sinr=12" "rsrp=-97"

new_case quectel-rm520n-wcdma
add_modem 0 ttyUSB2 2c7c0801 quectel-rm520n-wcdma.txt
run_modeminfo
expect 1 "device=Quectel RM520N-GL" "mode=UMTS" "csq_per=48" "rssi=-80" "sinr=-6" \
	"lac=1A2B" "cid=1F2E3D" "arfcn=10700" "lteca=" "chiptemp=29"

new_case quectel-rm520n-decimal
add_modem 0 ttyUSB2 2c7c0801 quectel-rm520n-lte.txt
uci_add "modeminfo.@general[0]=general"
uci_add "modeminfo.@general[0].decimail=1"
run_modeminfo
expect 1 "lac=6699" "cid=11256111"

# +CSQ: 0 is a valid reading (-113 dBm); the END fallback must not append a
# second set of assignments to the eval string.
new_case generic-csq0
add_modem 0 ttyUSB0 "" generic-csq0.txt
run_modeminfo
expect 1 "device=--" "cops=Example Mobile" "mode=LTE" "reg=1" "csq_per=0" "csq_col=red" "rssi=-113"

# uci values are data: get_vars must not run shell syntax stored in them.
new_case uci-value-not-evaluated
add_modem 0 ttyUSB2 2c7c0801 quectel-rm520n-lte.txt
uci_add "modeminfo.@modeminfo[0].device_qmi=/dev/cdc-wdm0;echo injected > $WORK/injected"
uci_add "modeminfo.@modeminfo[0].qmi_trap=x;echo injected > $WORK/injected"
run_modeminfo
ok "uci value executed" "$(cat "$WORK/injected" 2> /dev/null)" ""
expect 1 "device=Quectel RM520N-GL" "enbid=43969"

# qmi_mode '0' (QMI off, as the setup page's flag means it) reads the modem
# over the serial port; only "1" selects qminfo.
new_case qmi-mode-0
add_modem 0 ttyUSB2 2c7c0801 quectel-rm520n-lte.txt
uci_add "modeminfo.@modeminfo[0].qmi_mode=0"
run_modeminfo
ok "qminfo calls" "$(grep -c '^qminfo' "$WORK/log")" 0
expect 1 "device=Quectel RM520N-GL" "enbid=43969"
new_case qmi-mode-1
uci_add "modeminfo.@modeminfo[0]=modeminfo"
uci_add "modeminfo.@modeminfo[0].qmi_mode=1"
uci_add "modeminfo.@modeminfo[0].device_qmi=/dev/cdc-wdm0"
uci_add "modeminfo.@modeminfo[0].qmi_trap=qmi"
env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" \
	"$SH" "$WORK/root/usr/share/modeminfo/modeminfo" > /dev/null 2>&1
ok "qminfo call" "$(grep '^qminfo' "$WORK/log")" "qminfo /dev/cdc-wdm0 --json --qmi"
# two QMI modems whose qminfo prints nothing (it exits 0 on its error
# paths): the output stays valid JSON
uci_add "modeminfo.@modeminfo[1]=modeminfo"
uci_add "modeminfo.@modeminfo[1].qmi_mode=1"
uci_add "modeminfo.@modeminfo[1].device_qmi=/dev/cdc-wdm1"
uci_add "modeminfo.@modeminfo[1].qmi_trap=qmi"
run_modeminfo
ok "two empty qminfo answers" "$(tr -d ' \t\n' < "$WORK/out")" '{"modem":[{},{}]}'

# Hex cell IDs must be converted without relying on awk reading "0x..."
# strings: gawk (the router's awk) turns sprintf("%d", "0x2F") into 0.
for c in "qualcomm-ln940 1bc71900" "qualcomm-lm960 1bc71040" "dell-dw5821e 413c81d7" \
	"huawei 12d11506" "fibocom-fm350 0e8d7126"; do
	new_case "${c% *}"
	add_modem 0 ttyUSB2 "${c#* }" "${c% *}.txt"
	run_modeminfo
	expect 1 "enbid=43969" "cell=47"
done

new_case fibocom-fm150
add_modem 0 ttyUSB2 2cb70104 fibocom-fm150.txt
run_modeminfo
expect 1 "mode=LTE" "lac=6699" "cid=11256111" "arfcn=1300" "pci=123"
# FM150/NL952 print LAC and CID in decimal: eNB ID and cell come from the
# decimal CID, and decimail must not convert them a second time.
expect 1 "enbid=43969" "cell=47"

new_case fibocom-fm150-decimail
add_modem 0 ttyUSB2 2cb70104 fibocom-fm150.txt
uci_add "modeminfo.@general[0].decimail=1"
run_modeminfo
expect 1 "lac=6699" "cid=11256111" "enbid=43969" "cell=47"

# Carrier aggregation lines ("SCC1 info:", "SCC1:") must match with gawk,
# which has no \d in regular expressions.
for c in "qualcomm-ca 1bc71900" "dell-ca 413c81d7"; do
	new_case "${c% *}"
	add_modem 0 ttyUSB2 "${c#* }" qualcomm-ca.txt
	run_modeminfo
	expect 1 "mode=LTE" "bwdl=5" "lteca=2" "scc=+7+20" "bwca=50"
done

new_case thales-ca
add_modem 0 ttyUSB2 1e2d00b7 thales-ca.txt
run_modeminfo
expect 1 "mode=LTE" "bwdl=5" "lteca=1" "scc=+7" "bwca=40" "enbid=43969" "cell=47"

new_case fibocom-fm150-ca
add_modem 0 ttyUSB2 2cb70104 fibocom-fm150-ca.txt
run_modeminfo
expect 1 "mode=LTE" "lteca=1"

# FIBOCOM +GTCAINFO (NL668/NL678): line "1" is the primary cell, line "2" a
# secondary cell; lteca counts the secondary cells (the primary cell line
# was counted too). The lines follow the field positions the script reads.
new_case fibocom-gtcainfo
printf '%s\n' '+COPS: 0,0,"Example Mobile",7' '+CSQ: 20,99' '+GTCCINFO:' 'LTE service cell:' \
	'1,2,001,01,6699,11256111,1300,123,50,50,40,30,40,50' '+GTCAINFO: 1,0,0,123,1300,100' \
	'+GTCAINFO: 2,0,234,3350,100' '+GTCAINFO: 2,0,345,6300,100' '+CGMM: NL668' > "$WORK/fibocom-gtcainfo.txt"
grep -v '^+GTCAINFO: 2' "$WORK/fibocom-gtcainfo.txt" > "$WORK/fibocom-gtcainfo-pcc.txt"
FIX_SAVED=$FIX; FIX=$WORK
add_modem 0 ttyUSB2 2cb70104 fibocom-gtcainfo.txt
run_modeminfo
expect 1 "mode=LTE" "arfcn=1300" "lteca=2"
new_case fibocom-gtcainfo-pcc
add_modem 0 ttyUSB2 2cb70104 fibocom-gtcainfo-pcc.txt
run_modeminfo
expect 1 "mode=LTE" "arfcn=1300" "lteca=0"
FIX=$FIX_SAVED
# the CA block reads the same "+GTCAINFO: 2" lines for the bands; the
# script's ch_to_band path is pointed at the relocated copy here
sed "s#/usr/share/modeminfo#$WORK/root/usr/share/modeminfo#g" \
	"$WORK/root/usr/share/modeminfo/scripts/FIBOCOM" > "$WORK/fibocom-relocated"
ok "FIBOCOM LTE_CA|SCC|BWCA" "$(env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" -c '
	. "$1/scripts/modeminfo"; . "$2"
	FAMILY=FIBOCOM; s=0; O=$(cat "$3")
	modem_data > /dev/null 2>&1; echo "$LTE_CA|$SCC|$BWCA"' sh "$WORK/root/usr/share/modeminfo" "$WORK/fibocom-relocated" "$WORK/fibocom-gtcainfo.txt")" "2|+7+20|50"

# MEIGLINK: ^CELLINFO answers with a blank after the colon ("^CELLINFO: LTE,"),
# the form its CA lines are matched in; the LTE fields must still be read.
# The fixture follows the field positions the MEIGLINK script reads.
new_case meiglink-lte
add_modem 0 ttyUSB2 2dee4d22 meiglink-lte.txt
run_modeminfo
expect 1 "mode=LTE" "lac=1A2B" "cid=ABC12F" "arfcn=1300" "pci=123" "rsrp=-95" \
	"rsrq=-10" "sinr=4" "bwdl=5" "enbid=43969" "cell=47" "lteca=0"
# lteca is the number of secondary cells: the serving cell line is not one
# (it gave lteca=1 for one carrier); the SCC lines follow the field
# positions the script reads (bandwidth $6, band $7)
new_case meiglink-ca
cp "$FIX/meiglink-lte.txt" "$WORK/meiglink-ca.txt"
printf '%s\n' '^CELLINFO: "SCC",0,0,0,0,50,7' '^CELLINFO: "SCC",0,0,0,0,50,20' >> "$WORK/meiglink-ca.txt"
FIX_SAVED=$FIX; FIX=$WORK
add_modem 0 ttyUSB2 2dee4d22 meiglink-ca.txt
FIX=$FIX_SAVED
run_modeminfo
expect 1 "mode=LTE" "lteca=2" "scc=+7+20"

# A vendor script must restore IFS after modem_data; the caller keeps running
# word splitting (later sections, kill $(pgrep ...)) with it.
ifs_after_modem_data() { # FAMILY FIXTURE (a name in tests/fixtures or an absolute path)
	env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" -c '
		. "$1/scripts/modeminfo"; . "$1/scripts/$2"
		FAMILY=$2; s=0; O=$(cat "$3")
		modem_data > /dev/null 2>&1
		printf "[%s]" "$IFS" | od -An -c | tr -d " \n"' sh \
		"$WORK/root/usr/share/modeminfo" "$1" "$(case "$2" in /*) echo "$2" ;; *) echo "$FIX/$2" ;; esac)"
}
new_case intel-fm350-ifs
ok "IFS after INTEL_FM350 modem_data" "$(ifs_after_modem_data INTEL_FM350 fibocom-fm350.txt)" \
	"$("$SH" -c 'printf "[%s]" "$IFS" | od -An -c | tr -d " \n"')"

new_case sierra-ifs
printf '%s\n' 'Sierra Wireless' 'EM7455' 'SWI9X30C' '*CNTI: 0,LTE' '+CEREG: 2,1,"1A2B","ABC12F",7' > "$WORK/sierra.txt"
ok "IFS after SIERRA modem_data" "$(ifs_after_modem_data SIERRA "$WORK/sierra.txt")" \
	"$("$SH" -c 'printf "[%s]" "$IFS" | od -An -c | tr -d " \n"')"

# Values of one modem must not leak into the next section's JSON.
new_case two-modems
add_modem 0 ttyUSB2 2c7c0801 quectel-rm520n-endc.txt
add_modem 1 ttyUSB0 "" generic-csq0.txt
run_modeminfo
expect 1 "cid=ABC12F" "pci=123" "enbid=43969" "cell=47"
expect 2 "device=--" "lac=--" "cid=" "pci=" "enbid=" "cell=" "scc=" "bwca=" "lteca=" "chiptemp=--" \
	"nr_rsrp=" "nr_sinr=" "nr_rsrq=" "nr_arfcn=" "nr_band=" "nr_pci="

# modeminfo-telegram plugin: ch_to_band is an awk program, the plugin must
# run it rather than source it. jsonfilter is a stub printing $JSONFILTER_OUT
# ($JSONFILTER_OUT.1 for modem section 1 when that file exists).
# Skipped under bash: the plugin's "$['modem']..." is bash's legacy $[ ]
# arithmetic there, while ash (the router shell) keeps it literal.
new_case telegram-plugin
if "$SH" -c '[ -n "${BASH_VERSION:-}" ]'; then
	echo "SKIP $CASE: needs an ash-compatible sh (run sh tests/run.sh --busybox)"
else
add_modem 0 ttyUSB2 2c7c0801 quectel-rm520n-lte.txt
sed "s#/usr/share/modeminfo#$WORK/root/usr/share/modeminfo#g" \
	"$WORK/root/usr/lib/telegrambot/plugins/modeminfo.sh" > "$WORK/telegram.sh"
cat > "$WORK/jsonfilter.out" << 'END'
export MODE='LTE'; export DEVICE='Quectel RM520N-GL'; export CH='1300'; export COPS='Example  Exporter *';
export PERS='58'; export CA='0'; export RSSI='-67'; export RSRP='-97'; export RSRQ='-11'; export SINR='8';
export ENBID='43969'; export PCI='123'; export CELL='47'; export DIST=''; export SB='';
END
env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" AT_FIXTURES="$WORK/at" STUB_LOG="$WORK/log" \
	JSONFILTER_OUT="$WORK/jsonfilter.out" "$SH" "$WORK/telegram.sh" > "$WORK/out" 2> "$WORK/err"
ok "telegram plugin exit status" "$?" 0
ok "telegram plugin band line" "$(grep -c '^\*BAND:\* 3$' "$WORK/out")" 1
# values reach the message as jsonfilter quoted them: no word splitting,
# globbing or removal of the text "export"
ok "telegram plugin operator line" "$(grep -c '^\*Operator:\* Example  Exporter \* ' "$WORK/out")" 1
# 3G/2G messages print LAC/CID, so the plugin must ask jsonfilter for them.
cat > "$WORK/jsonfilter.out" << 'END'
export MODE='UMTS'; export DEVICE='Quectel RM520N-GL'; export CH='10700'; export COPS='Example';
export PERS='58'; export CA='0'; export RSSI='-73'; export RSRP='--'; export RSRQ='--'; export SINR='-5';
export ENBID=''; export PCI=''; export CELL=''; export DIST=''; export SB=''; export LAC='1A2B'; export CID='ABC12F';
END
: > "$WORK/log"
env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" AT_FIXTURES="$WORK/at" STUB_LOG="$WORK/log" \
	JSONFILTER_OUT="$WORK/jsonfilter.out" "$SH" "$WORK/telegram.sh" > "$WORK/out" 2> "$WORK/err"
ok "telegram plugin LAC/CID line" "$(grep -c '^\*LAC/CID:\* 1A2B/ABC12F' "$WORK/out")" 1
ok "telegram plugin asks for lac and cid" "$(grep -c "LAC=\$\['modem'\]\[0\]\['lac'\] .*CID=\$\['modem'\]\[0\]\['cid'\]" "$WORK/log")" 1
ok "telegram plugin no NR line without NR values" "$(grep -c '^\*NR' "$WORK/out")" 0
# EN-DC: the NR leg gets its own lines
cat > "$WORK/jsonfilter.out" << 'END'
export MODE='LTE+NR'; export DEVICE='Quectel RM520N-GL'; export CH='1300'; export COPS='Example';
export PERS='58'; export CA='0'; export RSSI='-67'; export RSRP='-95'; export RSRQ='-11'; export SINR='4';
export ENBID='43969'; export PCI='123'; export CELL='47'; export DIST=''; export SB='';
export NR_RSRP='-90'; export NR_RSRQ='-11'; export NR_SINR='20'; export NR_BAND='78'; export NR_ARFCN='627264'; export NR_PCI='456';
END
: > "$WORK/log"
env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" AT_FIXTURES="$WORK/at" STUB_LOG="$WORK/log" \
	JSONFILTER_OUT="$WORK/jsonfilter.out" "$SH" "$WORK/telegram.sh" > "$WORK/out" 2> "$WORK/err"
ok "telegram plugin NR line" "$(grep -c '^\*NR:\* n78 ARFCN 627264 PCI 456$' "$WORK/out")" 1
ok "telegram plugin NR signal line" "$(grep -c '^\*NR RSRP/RSRQ/SINR:\* -90dBm/-11dB/20dB$' "$WORK/out")" 1
# EN-DC keeps the LTE lines of the anchor cell (it printed the 2G/3G
# RSSI and LAC/CID lines)
ok "telegram plugin EN-DC LTE lines" "$(grep -c -e '^\*RSSI/RSRP:\* -67dBm/-95dBm$' -e '^\*RSRQ/SINR:\* -11dB/4dB$' -e '^\*eNBID-Cell/PCI:\* 43969-47/123$' "$WORK/out")|$(grep -c '^\*LAC/CID:' "$WORK/out")" "3|0"
ok "telegram plugin asks for the NR keys" "$(grep -c "NR_RSRP=\$\['modem'\]\[0\]\['nr_rsrp'\] .*NR_PCI=\$\['modem'\]\[0\]\['nr_pci'\]" "$WORK/log")" 1
# two modems, the second without NR keys (jsonfilter prints nothing for
# an absent key): the NR values of the first must not reach the second
add_modem 1 ttyUSB3 2c7c0801 quectel-rm520n-lte.txt
cat > "$WORK/jsonfilter.out.1" << 'END'
export MODE='LTE'; export DEVICE='Quectel RM520N-GL'; export CH='1300'; export COPS='Example';
export PERS='58'; export CA='0'; export RSSI='-67'; export RSRP='-97'; export RSRQ='-11'; export SINR='8';
export ENBID='43969'; export PCI='124'; export CELL='48'; export DIST=''; export SB='';
END
: > "$WORK/log"
env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" AT_FIXTURES="$WORK/at" STUB_LOG="$WORK/log" \
	JSONFILTER_OUT="$WORK/jsonfilter.out" "$SH" "$WORK/telegram.sh" > "$WORK/out" 2> "$WORK/err"
ok "telegram plugin two modems: NR lines of the first only" "$(grep -c '^\*Modem [12]\*' "$WORK/out")|$(grep -c '^\*NR:\*' "$WORK/out")|$(sed -n '/^\*Modem 2\*/,$p' "$WORK/out" | grep -c '^\*NR')" "2|1|0"
fi

# Every AT exchange runs under "timeout 10" so a hung port cannot block the
# poll, and the run no longer kills atinout processes it did not start.
new_case atinout-timeout
add_modem 0 ttyUSB2 2c7c0801 quectel-rm520n-endc.txt
run_modeminfo
ok "atinout calls under timeout 10" "$(grep -c '^timeout 10 atinout ' "$WORK/log")" 1
ok "global pgrep/ps kill" "$(grep -c '^pgrep\|^ps' "$WORK/log")" 0
expect 1 "device=Quectel RM520N-GL" "enbid=43969"

# Without a timeout applet the plain atinout call is used.
# Without a timeout applet the watchdog path is used; it runs the real sleep
# (the sleep stub returns at once and would fire the watchdog). The port
# probe still sends "AT" on stdin to the backgrounded atinout.
no_timeout_run() {
	mv "$WORK/bin/timeout" "$WORK/timeout.off"
	mv "$WORK/bin/sleep" "$WORK/sleep.stub"
	ln -s "$(command -v sleep)" "$WORK/bin/sleep"
	run_modeminfo
	rm "$WORK/bin/sleep"
	mv "$WORK/sleep.stub" "$WORK/bin/sleep"
	mv "$WORK/timeout.off" "$WORK/bin/timeout"
}
new_case atinout-no-timeout
add_modem 0 ttyUSB2 2c7c0801 quectel-rm520n-endc.txt
no_timeout_run
ok "plain atinout call" "$(grep -c '^atinout ' "$WORK/log")" 1
expect 1 "device=Quectel RM520N-GL" "enbid=43969"
new_case no-timeout-stdin-closed
add_modem 0 ttyUSB2 2c7c0801 quectel-rm520n-endc.txt
STDIN_CLOSED=1 no_timeout_run
expect 1 "device=Quectel RM520N-GL" "enbid=43969"
new_case probe-no-timeout-stdin-closed
uci_add "modeminfo.@modeminfo[0]=modeminfo"
add_port ttyUSB0 2c7c0801 quectel-rm520n-endc.txt
STDIN_CLOSED=1 no_timeout_run
ok "stored port" "$(grep '^modeminfo.@modeminfo\[0\].device=' "$WORK/uci")" "modeminfo.@modeminfo[0].device=$WORK/devfs/ttyUSB0"
new_case probe-no-timeout
uci_add "modeminfo.@modeminfo[0]=modeminfo"
add_port ttyUSB0 2c7c0801 quectel-rm520n-endc.txt
no_timeout_run
ok "probe command on stdin" "$(grep '^atinout-stdin' "$WORK/log" | sort -u)" "atinout-stdin AT"
ok "stored port" "$(grep '^modeminfo.@modeminfo\[0\].device=' "$WORK/uci")" "modeminfo.@modeminfo[0].device=$WORK/devfs/ttyUSB0"

# Without a timeout applet (busybox builds without one) at_exchange runs
# atinout under a shell watchdog. The wrapper is called the way the scripts
# call it, inside $(...). $WORK/binw has no timeout, a sleep stand-in that
# records its pid and runs the real sleep, and an atinout stand-in:
# AT_MODE=hang records its pid and sleeps 30 s, otherwise it echoes its
# input and arguments and exits 3.
REAL_SLEEP=$(command -v sleep)
mkdir -p "$WORK/binw"
for t in cat grep kill rm; do
	p=$(command -v "$t") || continue
	case "$p" in /*) ln -s "$p" "$WORK/binw/$t" ;; esac
done
printf '#!/bin/sh\necho $$ >> "$WD_PIDS"\nexec %s "$@"\n' "$REAL_SLEEP" > "$WORK/binw/sleep"
printf '#!/bin/sh\nif [ "$AT_MODE" = hang ]; then echo $$ >> "$WD_PIDS"; exec %s 30; fi\n[ "$AT_MODE" = slow ] && %s 1\ncat\necho "args $*"\nexit 3\n' "$REAL_SLEEP" "$REAL_SLEEP" > "$WORK/binw/atinout"
chmod 755 "$WORK/binw/sleep" "$WORK/binw/atinout"
# wd_call MODE AT_TIMEOUT: prints "elapsed_s|rc|output|live pids"
wd_call() {
	: > "$WORK/wd.pids"
	env -i PATH="$WORK/binw" WD_PIDS="$WORK/wd.pids" AT_MODE="$1" "$SH" -c '
		. "$1"
		[ "$2" = 10 ] || AT_TIMEOUT=$2
		command -v timeout > /dev/null && echo "timeout present"
		s=$(date +%s 2> /dev/null || echo 0)
		out=$(echo AT | at_exchange - /dev/ttyUSB9 -)
		rc=$?
		e=$(date +%s 2> /dev/null || echo 0)
		live=
		for p in $(cat "$WD_PIDS"); do kill -0 "$p" 2> /dev/null && live="$live $p"; done
		echo "$((e - s))|$rc|$out|$live"' sh "$WORK/root/usr/share/modeminfo/scripts/modeminfo" "$2"
}
ln -s "$(command -v date)" "$WORK/binw/date"
new_case atinout-watchdog
r=$(wd_call ok 10)
ok "normal call: rc, output, no live sleep" "${r#*|}" "3|AT
args - /dev/ttyUSB9 -|"
ok "normal call returns in under 2 s" "$([ "${r%%|*}" -le 1 ] && echo fast)" fast
# atinout answering after 1 s: the watchdog's sleep has started (its pid is
# recorded) and must be gone right after the call returns.
r=$(wd_call slow 10)
ok "slow call: rc, output, no live sleep" "${r#*|}" "3|AT
args - /dev/ttyUSB9 -|"
ok "slow call: watchdog sleep was running" "$(grep -c . "$WORK/wd.pids")" 1
r=$(wd_call hang 1)
ok "hung call: killed, no live atinout or sleep" "${r#*|}" "143||"
ok "hung call returns after the 1 s limit" "$([ "${r%%|*}" -ge 1 ] && [ "${r%%|*}" -le 3 ] && echo limited)" limited

# Modem strings are JSON-escaped (backslash, quote, control characters).
new_case json-escape
add_modem 0 ttyUSB2 2c7c0801 quectel-rm520n-escape.txt
run_modeminfo
expect 1 'cops=Example\\Mobile' 'device=Quectel RM520N-GL \"EU\"' 'firmware=RM520NGLAAR01A01M4G\tB' "enbid=43969"

# With decimail unset, modem_data must not print test errors such as
# "[: =: unary operator expected" (unquoted $(uci ...) operand).
modem_data_stderr() { # FAMILY FIXTURE
	env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" -c '
		. "$1/scripts/modeminfo"; . "$1/scripts/$2"
		FAMILY=$2; s=0; O=$(cat "$3")
		modem_data 2>&1 > /dev/null' sh \
		"$WORK/root/usr/share/modeminfo" "$1" "$FIX/$2"
}
for c in "QUECTEL quectel-rm520n-endc.txt" "QUALCOMM qualcomm-ca.txt" \
	"THALES thales-ca.txt" "HUAWEI huawei.txt"; do
	new_case "decimail-unset-${c% *}"
	ok "stderr of modem_data" "$(modem_data_stderr ${c% *} ${c#* })" ""
done

# GOSUN (not packaged) reads "Show decimal" from the general section like
# every other vendor script.
new_case gosun-decimal
uci_add "modeminfo.@general[0]=general"
uci_add "modeminfo.@general[0].decimail=1"
printf '%s\n' '+COPS: 0,0,"Example Mobile",7' \
	'+EEMLTESVC: 1,2,3,6699,123,1300,7,8,5,50,20,40,13,14,15,16,17,18,19,20,11256111' > "$WORK/gosun.txt"
ok "GOSUN LAC|CID with decimail" "$(env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" -c '
	. "$1/scripts/modeminfo"; . "$1/scripts/GOSUN"
	FAMILY=GOSUN; s=0; O=$(cat "$2")
	modem_data > /dev/null 2>&1; echo "$LAC|$CID"' sh "$WORK/root/usr/share/modeminfo" "$WORK/gosun.txt")" "6699|11256111"

# DIS_SIMCOM_A7XXX (disabled upstream, not packaged): each secondary cell
# of +ZCAINFO is added once; "$SCx1 $SCx2" in one word ran the loop once;
# lteca is the number of secondary cells (it was 1 for two).
simcom_a7_scc() { # ZCAINFO_LINE
	printf '%s\n' '+COPS: 0,0,"Example Mobile",7' "$1" > "$WORK/simcom.txt"
	env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" -c '
		. "$1/scripts/modeminfo"; . "$1/scripts/DIS_SIMCOM_A7XXX"
		FAMILY=DIS_SIMCOM_A7XXX; s=0; O=$(cat "$2")
		modem_data > /dev/null 2>&1; echo "$SCC|$BWCA|$LTE_CA"' sh "$WORK/root/usr/share/modeminfo" "$WORK/simcom.txt"
}
new_case simcom-a7-ca
ok "two SCCs" "$(simcom_a7_scc '+ZCAINFO: 0;1,1,1300,3,20;1,1,3350,7,10')" "+1300+3350|30|2"
ok "one SCC" "$(simcom_a7_scc '+ZCAINFO: 0;1,1,1300,3,20')" "+1300|20|1"

# ch_to_band rows from the downlink edges of 3GPP TS 36.101 (EARFCN) and
# TS 38.101-1/-2 (NR-ARFCN): B5 869-894 MHz, n20 791-821 MHz, n71 617-652
# MHz, n257 26.5-29.5 GHz, n258 24.25-27.5 GHz. Where rows overlap the
# first row by index wins; the n18 and n260 rows are also checked as text.
new_case ch-to-band-rows
C2B=$WORK/root/usr/share/modeminfo/scripts/ch_to_band
# LTE rows: downlink ranges of 3GPP TS 36.101 table 5.7.3-1
for c in "LTE 2525 5" "5GNR 162000 n20" "5GNR 168000 0" "5GNR 125000 n71" \
	"5GNR 2090000 n257" "5GNR 2030000 n258" "LTE 5100 12" "LTE 9700 29" "LTE 42000 42" \
	"LTE 66500 66" "LTE 68700 71" "LTE 9000 26"; do
	set -- $c
	ok "$1 $2" "$(awk -f "$C2B" "$1" "$2")" "$3"
done
# overlapping rows: the first row by index wins in every awk (428000 is in
# the n1, n65 and n66 rows; "for (i in ...)" gave n65 in busybox awk)
ok "5GNR 428000 first row" "$(awk -f "$C2B" 5GNR 428000)" n1
# NR rows: the downlink rows of NR_BANDS in luci-app-modeminfo main.js,
# in its order (the table had uplink-only bands such as n80-n89 and n66/n70
# by their uplink range, and n77 before n78)
MAINJS=$TOP/luci/applications/luci-app-modeminfo/htdocs/luci-static/resources/view/modem/main.js
sed -n "s/^	{ min: \([0-9]*\), max: \([0-9]*\), name: '\([0-9]*\)'.*/\1-\2:n\3/p" "$MAINJS" > "$WORK/nrjs"
sed -n 's/^    nr_bands\[[0-9]*\] *= "\([0-9]*-[0-9]*:n[0-9]*\)"$/\1/p' "$C2B" | head -n "$(grep -c . "$WORK/nrjs")" > "$WORK/nrawk"
ok "NR rows of main.js ($(grep -c . "$WORK/nrjs"))" "$(tr '\n' ' ' < "$WORK/nrawk")" "$(tr '\n' ' ' < "$WORK/nrjs")"
for c in "5GNR 627264 n78" "5GNR 660000 n77" "5GNR 290000 n75" "5GNR 303500 n74" "5GNR 400000 n70" \
	"5GNR 430000 n1" "5GNR 436000 n66" "5GNR 345000 0" "5GNR 330000 0" "LTE+NR 627264 n78"; do
	set -- $c
	ok "$1 $2" "$(awk -f "$C2B" "$1" "$2")" "$3"
done
ok "n18 row" "$(grep -c '"172000-175000:n18"' "$C2B")" 1
# GSM ARFCN 955-1023 is E-GSM 900 (qminfo says EGSM900), not "DCS900" or
# "DSC900"; the Network page table uses the same name
ok "GSM 1000|512|1" "$(awk -f "$C2B" GSM 1000)|$(awk -f "$C2B" GSM 512)|$(awk -f "$C2B" GSM 1)" "EGSM900|DCS1800|GSM900"
ok "main.js ARFCN 955-1023 band" "$(grep -A1 'rfcn >= 955   && rfcn <= 1023' "$MAINJS" | grep -o "band: '[A-Z0-9]*'")" "band: 'EGSM900'"
# n260, 37-40 GHz: 2229166-2279165 (the last channel is 2279165, not 2279166)
ok "n260 row" "$(grep -c '"2229166-2279165:n260"' "$C2B")" 1

# A channel number from the modem reaches the ch_to_band command line that
# awk runs through sh (FIBOCOM, INTEL, INTEL_FM350, QUALCOMM_LM960, SIMCOM):
# it must be a number before it gets there, or the modem's answer runs as a
# shell command on every poll.
ch_inject() { # FAMILY: run modem_data on $WORK/inject.txt
	env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" -c '
		. "$1/scripts/modeminfo"; . "$1/scripts/$2"
		FAMILY=$2; s=0; O=$(cat "$3")
		modem_data > /dev/null 2>&1' sh "$WORK/root/usr/share/modeminfo" "$1" "$WORK/inject.txt"
}
new_case ch-to-band-channel-not-run
P=";echo>$WORK/injected"
printf '%s\n' '+COPS: 0,0,"Example Mobile",7' '+CSQ: 20,99' '+GTCCINFO:' 'LTE service cell:' \
	'1,2,001,01,1A2B,ABC12F,514,7B,50,50,40,30,40,50' 'PCC: 1,123,1300' "SCC1: 1,2,3,4,5$P,100" \
	'+CGMM: FM150' > "$WORK/inject.txt"
rm -f "$WORK/injected"; ch_inject FIBOCOM
ok "FIBOCOM SCC channel run as a command" "$([ -e "$WORK/injected" ] && echo yes || echo no)" no
printf '%s\n' '+COPS: 0,0,"Example Mobile",7' '+CEREG: 2,1,"1A2B","ABC12F",7' "SCC1: 1,2,3,4,5$P,100" > "$WORK/inject.txt"
rm -f "$WORK/injected"; ch_inject INTEL_FM350
ok "INTEL_FM350 SCC channel run as a command" "$([ -e "$WORK/injected" ] && echo yes || echo no)" no
printf '%s\n' '+COPS: 0,0,"Example Mobile",7' '+CEREG: 2,1,"1A2B","ABC12F",7' '+XLEC: 0,2,3,3' \
	"+RSRP: 123,1300,-90,7,3$P,-95" > "$WORK/inject.txt"
rm -f "$WORK/injected"; ch_inject INTEL
ok "INTEL +RSRP channel run as a command" "$([ -e "$WORK/injected" ] && echo yes || echo no)" no
printf '%s\n' '+COPS: 0,0,"Example Mobile",7' '+CEREG: 2,1,"1A2B","ABC12F",7' \
	"CAINFO: x,1300,3,123,-95,-70,-10,50,9,10,11,12,13,5$P,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48" > "$WORK/inject.txt"
rm -f "$WORK/injected"; ch_inject QUALCOMM_LM960
ok "QUALCOMM_LM960 CAINFO channel run as a command" "$([ -e "$WORK/injected" ] && echo yes || echo no)" no
printf '%s\n' '+COPS: 0,0,"Example Mobile",7' 'SIMCOM INCORPORATED' 'SIMCOM_SIM7600E-H' \
	'+CGMR: LE20B04SIM7600M22' '001010123456789' '+ICCID: 89001010000000000019' '490154203237518' \
	'+CPMUTEMP: 30' '+CNSMOD: 0,8' \
	'+CPSI: LTE,Online,001-01,0x1A2B,11256111,123,EUTRAN-BAND3,1300,5,5,-100,-950,-650,15' \
	'+CEREG: 2,1,1A2B,ABC12F' "+CA_Scell: 1,2,5$P,4,5" > "$WORK/inject.txt"
rm -f "$WORK/injected"; ch_inject SIMCOM
ok "SIMCOM CA_Scell channel run as a command" "$([ -e "$WORK/injected" ] && echo yes || echo no)" no
# a numeric channel still reaches ch_to_band (EARFCN 1300 is band 3), also
# with a blank or CR around it, as sh passed it before; the
# script's ch_to_band path is pointed at the relocated copy for this case
printf '%s\n' '+COPS: 0,0,"Example Mobile",7' '+CEREG: 2,1,"1A2B","ABC12F",7' "$(printf 'SCC1: 1,2,3,4, 1300\r,100')" > "$WORK/inject.txt"
sed "s#/usr/share/modeminfo#$WORK/root/usr/share/modeminfo#g" \
	"$WORK/root/usr/share/modeminfo/scripts/INTEL_FM350" > "$WORK/fm350-relocated"
ok "INTEL_FM350 numeric channel" "$(env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" -c '
	. "$1/scripts/modeminfo"; . "$2"
	FAMILY=INTEL_FM350; s=0; O=$(cat "$3")
	modem_data > /dev/null 2>&1; echo "$SCC"' sh "$WORK/root/usr/share/modeminfo" "$WORK/fm350-relocated" "$WORK/inject.txt")" "+3"

# The poll interval is applied by the LuCI views; the backend never sleeps.
new_case no-backend-sleep
add_modem 0 ttyUSB2 2c7c0801 quectel-rm520n-lte.txt
uci_add "modeminfo.@general[0]=general"
uci_add "modeminfo.@general[0].delay=10"
run_modeminfo
ok "sleep calls" "$(grep -c '^sleep' "$WORK/log")" 0

# Port probing (get_port): only when the device is unset, not a tty or gone;
# sends only "AT" and stops at the first port that answers OK.
probes() {
	grep -c '^atinout - ' "$WORK/log"
}
new_case probe-configured-port
add_modem 0 ttyUSB2 2c7c0801 quectel-rm520n-lte.txt
add_port ttyUSB3 "" generic-csq0.txt
run_modeminfo
ok "probes with a configured, present port" "$(probes)" 0

new_case probe-unset
uci_add "modeminfo.@modeminfo[0]=modeminfo"
add_port ttyUSB0 2c7c0801 quectel-rm520n-endc.txt
add_port ttyUSB1 "" ""
add_port ttyUSB3 "" ""
run_modeminfo
ok "stored port" "$(grep '^modeminfo.@modeminfo\[0\].device=' "$WORK/uci")" "modeminfo.@modeminfo[0].device=$WORK/devfs/ttyUSB0"
ok "probe commands" "$(grep '^atinout-stdin' "$WORK/log" | sort -u)" "atinout-stdin AT"
ok "probes" "$(probes)" 3
expect 1 "device=Quectel RM520N-GL" "enbid=43969"

new_case probe-first-answer
uci_add "modeminfo.@modeminfo[0]=modeminfo"
uci_add "modeminfo.@modeminfo[0].device=auto"
add_port ttyUSB1 2c7c0801 quectel-rm520n-lte.txt
add_port ttyUSB0 "" generic-csq0.txt
run_modeminfo
ok "stored port" "$(grep '^modeminfo.@modeminfo\[0\].device=' "$WORK/uci")" "modeminfo.@modeminfo[0].device=$WORK/devfs/ttyUSB1"
ok "ttyUSB0 probed after a hit" "$(grep -c '^atinout - .*ttyUSB0' "$WORK/log")" 0
expect 1 "device=Quectel RM520N-GL"

new_case probe-missing-port
uci_add "modeminfo.@modeminfo[0]=modeminfo"
uci_add "modeminfo.@modeminfo[0].device=$WORK/devfs/ttyUSB9"
add_port ttyUSB0 2c7c0801 quectel-rm520n-lte.txt
run_modeminfo
ok "stored port" "$(grep '^modeminfo.@modeminfo\[0\].device=' "$WORK/uci")" "modeminfo.@modeminfo[0].device=$WORK/devfs/ttyUSB0"
expect 1 "device=Quectel RM520N-GL"

# No port answers the probe: nothing is stored and the output stays valid.
new_case probe-no-answer
uci_add "modeminfo.@modeminfo[0]=modeminfo"
add_port ttyUSB0 "" ""
add_port ttyUSB1 "" ""
run_modeminfo
ok "stored port" "$(grep -c '^modeminfo.@modeminfo\[0\].device=' "$WORK/uci")" 0
ok "probes" "$(probes)" 2
expect 1 "device=--" "mode=--"

# NR5G-SA servingcell line, field order from the Quectel RG520N&RG525F&RG5x0F&
# RM5x0N Series AT Commands Manual V1.0.0 (2023-07-31), 5.20 AT+QENG.
new_case quectel-rm520n-sa
add_modem 0 ttyUSB2 2c7c0801 quectel-rm520n-sa.txt
run_modeminfo
expect 1 "device=Quectel RM520N-GL" "mode=5GNR" "lac=1A2B3C" "cid=12AB34C05" "arfcn=627264" \
	"pci=123" "bwdl=12" "rsrp=-95" "rsrq=-11" "sinr=15" "rssi=-73" "lteca=1" "scc=+28" "bwca=120" \
	"enbid=" "cell=" "chiptemp=32" "nr_arfcn=627264" "nr_band=78" "nr_rsrp="

# Thales $QCSQ: <rscp>,<ecio>,<sir>,<pathloss>,<rssi> (Cinterion MV31-W AT
# Command Reference Guide 80762ST11160A Rev 2, 13.30); RSSI comes from it.
new_case thales-qcsq
add_modem 0 ttyUSB2 1e2d00b7 thales-qcsq.txt
run_modeminfo
expect 1 "mode=LTE" "rssi=-71" "lteca=1" "scc=+7"

# SIMCOM LTE with a secondary cell: BWCA is the aggregated bandwidth in MHz
# (20 MHz primary + 10 MHz secondary), not "<has_ca> <total>".
new_case simcom-bwca
printf '%s\n' '+COPS: 0,0,"Example Mobile",7' '+CNSMOD: 0,8' \
	'+CPSI: LTE,Online,250-01,0x1A2B,11256111,123,EUTRAN-BAND3,1300,5,5,-100,-950,-650,15' \
	'+CEREG: 2,1,1A2B,ABC12F' '+CA_Scell: 1,2,3350,4,3' > "$WORK/simcom.txt"
ok "LTE_CA|BWCA" "$(env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" -c '
	. "$1/scripts/modeminfo"; . "$1/scripts/SIMCOM"
	FAMILY=SIMCOM; s=0; O=$(cat "$2")
	modem_data > /dev/null 2>&1; echo "$LTE_CA|$BWCA"' sh "$WORK/root/usr/share/modeminfo" "$WORK/simcom.txt")" "1|30"
# lteca is the number of secondary cells (it was 1 for any number)
printf '%s\n' '+CA_Scell: 2,2,6300,4,3' >> "$WORK/simcom.txt"
ok "LTE_CA|BWCA of two SCCs" "$(env -i PATH="$WORK/bin" UCI_DB="$WORK/uci" STUB_LOG="$WORK/log" "$SH" -c '
	. "$1/scripts/modeminfo"; . "$1/scripts/SIMCOM"
	FAMILY=SIMCOM; s=0; O=$(cat "$2")
	modem_data > /dev/null 2>&1; echo "$LTE_CA|$BWCA"' sh "$WORK/root/usr/share/modeminfo" "$WORK/simcom.txt")" "2|40"

# SIMCOM: the parsed fields are joined with "|", so an empty one (no LTE
# registration in +CEREG, no +CGMR/+ICCID answer) does not shift the later
# values; 3G keeps the +CSQ RSSI. The +CPSI lines follow the field positions
# the SIMCOM script reads, they are not copied from a manual.
new_case simcom-wcdma
add_modem 0 ttyUSB2 1e0e9001 simcom-wcdma-cereg.txt
run_modeminfo
expect 1 "mode=UMTS" "arfcn=10700" "lac=1A2B" "cid=ABC12F" "rssi=-73" "sinr=-5" "firmware=LE20B04SIM7600M22"

new_case simcom-wcdma-no-lte-reg
add_modem 0 ttyUSB2 1e0e9001 simcom-wcdma.txt
run_modeminfo
expect 1 "mode=UMTS" "arfcn=10700" "lac=--" "cid=" "rssi=-73" "sinr=-5"

# SIMCOM: +CEREG/+CREG give <tac>/<lac> and <ci> as quoted strings, and in
# +CREG: <n>,<stat>,<lac>,<ci> the LAC is the third value, not <stat>.
new_case simcom-quoted-cell
add_modem 0 ttyUSB2 1e0e9001 simcom-lte-quoted.txt
run_modeminfo
expect 1 "mode=LTE" "lac=1A2B" "cid=ABC12F" "enbid=43969" "cell=47"
new_case simcom-gsm-creg
add_modem 0 ttyUSB2 1e0e9001 simcom-gsm.txt
run_modeminfo
expect 1 "mode=GSM" "arfcn=60" "lac=1A2B" "cid=ABC12F"

new_case simcom-lte-no-sim
add_modem 0 ttyUSB2 1e0e9001 simcom-lte-nosim.txt
run_modeminfo
expect 1 "mode=LTE" "firmware=--" "iccid=--" "lac=1A2B" "rsrp=-95" "sinr=10" "arfcn=1300" "enbid=43969" "cell=47"

# HUAWEI without ^HFREQINFO: the channel comes from ^MONSC, the fourth
# comma field (the script reads the PCI from the sixth); the fixture follows
# the field positions the HUAWEI script reads.
new_case huawei-monsc-arfcn
add_modem 0 ttyUSB2 12d11506 huawei-wcdma.txt
run_modeminfo
expect 1 "mode=WCDMA" "arfcn=10700"

# HUAWEI WCDMA: SINR comes from the ^HCSQ fields (the WCDMA branch read an
# array that was never set), and the LTE-only RSRP/RSRQ stay unset. The
# fixture follows the field positions the HUAWEI script reads.
new_case huawei-wcdma
add_modem 0 ttyUSB2 12d11506 huawei-wcdma.txt
run_modeminfo
expect 1 "mode=WCDMA" "lac=1A2B" "cid=ABC12F" "sinr=8" "rsrp=--" "rsrq=--"

# HUAWEI LTE: ^HCSQ: "LTE",<rssi>,<rsrp>,<sinr>,<rsrq>; RSRP is the third
# field (-141 + value dBm), not the RSSI field before it.
new_case huawei-lte-rsrp
add_modem 0 ttyUSB2 12d11506 huawei-lte.txt
run_modeminfo
expect 1 "mode=LTE" "rssi=-61" "rsrp=-96" "sinr=10" "rsrq=-7.5"

# a listed modem whose modeminfo-serial-* package is not installed (or never
# built) uses the GENERIC AT script instead of a missing file
new_case huawei-no-serial-package
S=$WORK/root/usr/share/modeminfo/scripts
mv "$S/HUAWEI.at" "$WORK/HUAWEI.at.off"; mv "$S/HUAWEI" "$WORK/HUAWEI.off"
add_modem 0 ttyUSB2 12d11506 huawei.txt
run_modeminfo
ok "AT script" "$(grep -c "^atinout $S/GENERIC.at " "$WORK/log")|$(grep -c 'HUAWEI.at' "$WORK/log")" "1|0"
mv "$WORK/HUAWEI.at.off" "$S/HUAWEI.at"; mv "$WORK/HUAWEI.off" "$S/HUAWEI"

echo "modeminfo parser tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
