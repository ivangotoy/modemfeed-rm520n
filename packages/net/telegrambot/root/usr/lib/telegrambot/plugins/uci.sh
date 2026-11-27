#!/bin/sh
# parameters typed in the chat are data: no pathname expansion
set -f

ACTION=$1
VARIABLE=$2

case ${ACTION} in
	show) echo -en "\`\`\`$(uci show ${VARIABLE})\`\`\`" :;;
	get) echo -en " \`\`\`$(uci -q get ${VARIABLE})\`\`\`" :;;
	*) echo -en " Usage: */uci {show|get} [section]*" ;;
esac
