#!/bin/sh

IFS=
echo -ne "Available commands are:\n"

cd /usr/lib/telegrambot/plugins || exit 0

# one line per plugin: its file name without ".sh" (sed 's/.sh//' also
# cut any other character followed by "sh" out of a name)
for p in *.sh; do
	[ -f "$p" ] && echo -ne "*/${p%.sh}*\n"
done
