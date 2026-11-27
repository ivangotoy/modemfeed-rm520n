#!/bin/sh
# https://github.com/alexwbaule/telegramopenwrt/blob/master/plugins/wll_list
PLUGINS=$(dirname "$0")
for wifi in wlan0 wlan1
do
	if [ "${wifi}" == "wlan0" ]; then
		echo -en "-----------------*${wifi} - 2.4 Ghz*-----------------------\n"
	else
		echo -en "-----------------*${wifi} - 5 Ghz*-------------------------\n"
	fi
	macaddr=$(iw dev ${wifi} station dump | grep Station | grep -oE "([[:xdigit:]]{1,2}:){5}[[:xdigit:]]{1,2}" | awk '{printf $0 " "}')
	for lease in ${macaddr}
	do
		line=$(cat /tmp/dhcp.leases | grep ${lease})
		if [ $? == 0 ]; then
			# the host name is chosen by the DHCP client: print it with %s; the
			# state is a local ping of the IP (functions/ping.sh, mode 0644)
			echo "${line}" | awk -v dir="$PLUGINS" '{gsub( "\\*","\\*" ); gsub( "_","\\_" ); printf "Device: %s\nIP: %s\nMac: %s\nState: ", $4, $3, toupper($2);system("sh \047" dir "/functions/ping.sh\047 \047" $3 "\047 1");printf "\n"}'
		else
			cat /proc/net/arp | grep ${lease} | awk -v dir="$PLUGINS" '{gsub( "_","\\_" ); printf "IP: %s\nMac: %s\nState: ", $1, toupper($4);system("sh \047" dir "/functions/ping.sh\047 \047" $1 "\047 1");printf "\n"}'
		fi
		./functions/get_mac.sh "${lease}"
		echo -en "\n"
	done
	#echo -en "-----------------------------------------------------------\n"
done