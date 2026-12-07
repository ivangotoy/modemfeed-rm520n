#!/bin/sh
# /usr/libexec/qemu-vms/vnc-password.sh <qmp socket> <password file> <vm>
#
# Sets the VNC password of a VM started with "-vnc ...,password=on" over
# its QMP socket. The password is read from a file that must be mode 0600
# (it never appears on a command line). QEMU uses the first 8 characters.

qmp_sock="$1"
pw_file="$2"
vm="$3"

case "$(ls -l "$pw_file" 2> /dev/null)" in
-rw-------*) ;;
*)
	logger -t qemu-vms "WARNING: VM '$vm': vnc_password_file $pw_file missing or not mode 0600, VNC stays locked"
	exit 1
	;;
esac
IFS= read -r pw < "$pw_file"
pw=$(printf '%s' "$pw" | sed 's/\\/\\\\/g; s/"/\\"/g')
[ -n "$pw" ] || { logger -t qemu-vms "WARNING: VM '$vm': empty VNC password file, VNC stays locked"; exit 1; }

n=0
while [ ! -S "$qmp_sock" ]; do
	n=$((n + 1))
	[ "$n" -gt 30 ] && { logger -t qemu-vms "WARNING: VM '$vm': no QMP socket, VNC password not set"; exit 1; }
	sleep 1
done

# two replies: qmp_capabilities, then change-vnc-password ({"error": ...}
# when it failed)
ret=$(printf '{"execute":"qmp_capabilities"}\n{"execute":"change-vnc-password","arguments":{"password":"%s"}}\n' "$pw" |
	socat -t 2 - UNIX-CONNECT:"$qmp_sock" | grep -c '"return": *{}')
[ "$ret" = 2 ] || {
	logger -t qemu-vms "WARNING: VM '$vm': setting the VNC password over QMP failed"
	exit 1
}
logger -t qemu-vms "VM '$vm': VNC password set"
