#!/bin/sh
# parameters typed in the chat are data: no pathname expansion
set -f

ACTION=$1
PKG="$2 $3 $4 $5 $6"

# OpenWrt 25.12 and newer manage packages with apk, not opkg (openwrt.org
# opkg-to-apk cheat sheet)
PM=opkg
command -v opkg > /dev/null 2>&1 || ! command -v apk > /dev/null 2>&1 || PM=apk

update_(){
	$PM update > /dev/null 2>&1
	MSG="List updated."
}

list_(){
	if [ $PM = apk ]; then
		PKGS="$(apk list --upgradeable)"
	else
		PKGS="$(opkg list-upgradable)"
	fi
	MSG="\`\`\`\n$PKGS\`\`\`"
	if [ "$PKGS" ]; then
		MSG="Packages to upgrade are:\n${MSG}"
	else
		MSG="Noting to upgrade"
	fi
}

listpkg_(){
	PKGS="$($PM ${ACTION} ${PKG})"
	if [ "$PKGS" ]; then
		MSG="\`\`\`\n$PKGS\`\`\`"
	else
		set -- $PKG
		MSG="Package $* not found."
	fi
}

upgrade_(){
	# apk upgrade breaks OpenWrt (packages with missing conflicts and
	# dependencies); the wiki names attended sysupgrade instead
	if [ $PM = apk ]; then
		MSG="Not run: apk upgrade is unsafe on OpenWrt. Use LuCI Attended Sysupgrade or owut."
		return
	fi
	PKGS="$(opkg list-upgradable | awk '{print $1}')"
	opkg upgrade $(echo ${PKGS}) > /dev/null 2>&1
	MSG="Upgraded package(s):\n\`\`\`\n${PKGS}\`\`\`"
}

install_(){
	if [ $PM = apk ]; then
		apk add ${PKG} > /dev/null 2>&1
	else
		opkg ${ACTION} ${PKG} > /dev/null 2>&1
	fi
	rc=$?
	if [ $rc -eq 0 ]; then
		MSG="Package(s): $PKG installed."
	else
		MSG="Package(s): $PKG not installed ($PM exit code $rc)."
	fi
}

remove_(){
	if [ $PM = apk ]; then
		apk del ${PKG} > /dev/null 2>&1
	else
		opkg ${ACTION} ${PKG} > /dev/null 2>&1
	fi
	rc=$?
	if [ $rc -eq 0 ]; then
		MSG="Package(s): $PKG removed."
	else
		MSG="Package(s): $PKG not removed ($PM exit code $rc)."
	fi
}

installed_(){
	if [ $PM = apk ]; then
		PKGS="$(apk info)"
	else
		PKGS="$(opkg list-installed | awk '{print $1}')"
	fi
	# list-installed NAME: only the packages whose name matches NAME (a
	# shell pattern such as kmod-*)
	if [ -n "$2" ]; then
		SEL=
		for p in $PKGS; do
			case "$p" in
			$2) SEL="$SEL $p" ;;
			esac
		done
		PKGS=$SEL
	fi
	MSG="Installed package(s):\n\`\`\`\n$(echo ${PKGS})\`\`\`"
}

help_(){
	MSG="Usage: */opkg command [argument]*\n\
	Aviable commands ($PM):\n\
	\t\tupdate - update packages list\n\
	\t\tlist pkgmane - show package\n\
	\t\tinstall pkgname - install packages (max 5 package names)\n\
	\t\tremove pkgname - remove packages (max 5 package names)\n\
	\t\tlist-installed [pkgname] - list installed packages [package]\n\
	\t\tlist-upgrade - list upgradabe packages\n\
	\t\trun-upgrade - run upgrade upgradable packages\n\
	\t\thelp - this help."
}

case ${ACTION} in
	update)
		update_
		echo -en "$MSG"
	;;
	list)
		listpkg_
		echo -en "$MSG"
	;;
	list-upgrade)
		list_
		echo -en "$MSG"
	;;
	run-upgrade)
		upgrade_
		echo -en "$MSG"
	;;
	install)
		install_
		echo -en "$MSG"
	;;
	remove)
		remove_
		echo -en "$MSG"
	;;
	list-installed)
		installed_ "$@"
		echo -en "$MSG"
	;;
	*)
		help_
		echo -en "$MSG"
	;;
esac
