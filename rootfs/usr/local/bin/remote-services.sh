#!/bin/bash
# remote-services {ssh|smb|web} {on|off|status}
# remote-services {on|off|status}        (all services, legacy)
# ES 的远程服务开关直接调用。
FB=/usr/local/bin/filebrowser
FB_DB=/home/ark/.config/filebrowser.db

fb_running() {
	systemctl is-active --quiet filebrowser 2>/dev/null || pgrep -x filebrowser >/dev/null 2>&1
}

svc_ssh() {
	case "$1" in
		on)     systemctl enable --now ssh 2>/dev/null; echo 1 ;;
		off)    systemctl disable --now ssh 2>/dev/null; echo 0 ;;
		status) systemctl is-active --quiet ssh && echo 1 || echo 0 ;;
	esac
}

svc_smb() {
	case "$1" in
		on)     systemctl enable --now smbd nmbd 2>/dev/null; echo 1 ;;
		off)    systemctl disable --now smbd nmbd 2>/dev/null; echo 0 ;;
		status) systemctl is-active --quiet smbd && systemctl is-active --quiet nmbd && echo 1 || echo 0 ;;
	esac
}

svc_web() {
	case "$1" in
		on)
			if ! fb_running; then
				systemctl stop filebrowser-http 2>/dev/null
				systemd-run --unit=filebrowser --collect --property=Restart=on-failure \
					"$FB" -a 0.0.0.0 -p 80 -d "$FB_DB" -r / >/dev/null 2>&1 || \
					"$FB" -a 0.0.0.0 -p 80 -d "$FB_DB" -r / >/dev/null 2>&1 &
			fi
			echo 1
			;;
		off)
			systemctl stop filebrowser filebrowser-http 2>/dev/null
			pkill -x filebrowser 2>/dev/null
			echo 0
			;;
		status) fb_running && echo 1 || echo 0 ;;
	esac
}

svc_all() {
	case "$1" in
		on)
			systemctl enable --now NetworkManager-wait-online 2>/dev/null
			timedatectl set-ntp 1 2>/dev/null
			svc_ssh on; svc_smb on; svc_web on
			echo 1
			;;
		off)
			systemctl disable --now NetworkManager-wait-online 2>/dev/null
			timedatectl set-ntp 0 2>/dev/null
			svc_ssh off; svc_smb off; svc_web off
			echo 0
			;;
		status)
			[ "$(svc_ssh status)" = 1 ] && [ "$(svc_smb status)" = 1 ] && [ "$(svc_web status)" = 1 ] && echo 1 || echo 0
			;;
	esac
}

case "$1" in
	ssh|smb|web)
		[ -n "$2" ] || { echo "usage: remote-services $1 {on|off|status}" >&2; exit 2; }
		"svc_$1" "$2"
		;;
	on|off|status)
		svc_all "$1"
		;;
	*)
		echo "usage: remote-services {ssh|smb|web} {on|off|status}" >&2
		exit 2
		;;
esac
exit 0
