#!/bin/sh
# parameters typed in the chat are data: no pathname expansion
set -f

INTERFACE="$1"

if [ -n "$INTERFACE" ]; then
	echo -en "\`\`\`$(ifconfig $INTERFACE)\`\`\`"
else
	echo -en "Usage: */ifconfig {interface}*"
fi
