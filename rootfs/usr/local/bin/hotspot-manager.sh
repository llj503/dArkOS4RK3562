#!/bin/sh
# dArkOS hotspot manager: a dedicated AP interface beside the station link.
#
#   hotspot-manager.sh status
#   hotspot-manager.sh config
#   hotspot-manager.sh save SSID PASSWORD SECURITY
#   hotspot-manager.sh start
#   hotspot-manager.sh stop
#   hotspot-manager.sh clients
#   hotspot-manager.sh kick MAC
#
# It uses hostapd + dnsmasq on ap0, leaving wlan0 (or the USB station) alone.
set -u
RUN=/run/hotspot
CONF=/home/ark/.config/hotspot.conf
AP_IF=ap0
AP_IP=10.42.0.1
AP_CIDR=10.42.0.1/24
IW=/usr/sbin/iw
HOSTAPD=/usr/sbin/hostapd
HOSTAPD_CLI=/usr/sbin/hostapd_cli
DNSMASQ=/usr/sbin/dnsmasq
IP=/sbin/ip
NMCLI=/usr/bin/nmcli

umask 077

log() { printf '%s\n' "$*" >&2; }

config_value() {
	[ -f "$CONF" ] || return 1
	sed -n "s/^$1=//p" "$CONF" | head -n 1
}

default_ssid() {
	printf 'dArkOS 3562\n'
}

read_config() {
	SSID=$(config_value ssid)
	PASSWORD=$(config_value password)
	SECURITY=$(config_value security)
	[ -n "${SSID:-}" ] || SSID=$(default_ssid)
	[ -n "${SECURITY:-}" ] || SECURITY=open
	[ -n "${PASSWORD:-}" ] || PASSWORD=12345678
}

valid_text() {
	case "$1" in
		*'
'*|*'
'*) return 1 ;;
	esac
	[ "$(printf '%s' "$1" | tr -d '\r\n')" = "$1" ]
}

write_config() {
	ssid=$1 password=$2 security=$3
	valid_text "$ssid" && valid_text "$password" && valid_text "$security" || return 1
	[ ${#ssid} -ge 1 ] && [ ${#ssid} -le 32 ] || return 1
	case "$security" in
		open) [ -z "$password" ] || [ ${#password} -ge 8 ] ;;
		wpa2|wpa2/wpa3) [ ${#password} -ge 8 ] && [ ${#password} -le 63 ] || return 1 ;;
		*) return 1 ;;
	esac
	mkdir -p "$(dirname "$CONF")"
	tmp="$CONF.tmp.$$"
	{
		printf 'ssid=%s\n' "$ssid"
		printf 'password=%s\n' "$password"
		printf 'security=%s\n' "$security"
	} > "$tmp" || return 1
	chown ark:ark "$tmp" 2>/dev/null || true
	mv -f "$tmp" "$CONF" || return 1
}

station_iface() {
	sta=$("$NMCLI" -t -f DEVICE,TYPE,STATE device 2>/dev/null |
		awk -F: '$2=="wifi" && $1!="'"$AP_IF"'" && $3=="connected" {print $1; exit}')
	[ -n "$sta" ] || sta=$("$NMCLI" -t -f DEVICE,TYPE device 2>/dev/null |
		awk -F: '$2=="wifi" && $1!="'"$AP_IF"'" {print $1; exit}')
	[ -n "$sta" ] || sta=wlan0
	printf '%s\n' "$sta"
}

phy_for() {
	"$IW" dev "$1" info 2>/dev/null | awk '/wiphy/ {print $2; exit}'
}

channel_for() {
	info=$("$IW" dev "$1" info 2>/dev/null)
	ch=$(printf '%s\n' "$info" | awk '/channel/ {print $2; exit}')
	freq=$(printf '%s\n' "$info" | sed -n 's/.*(\([0-9][0-9]*\) MHz).*/\1/p' | head -n1)
	if [ -z "$ch" ]; then
		ch=6
		freq=2437
	fi
	# AIC supports AP+STA on separate channels. On DFS keep the AP out of CAC.
	# RK915's iface combination is one channel, so it must follow the station.
	if [ "$freq" -ge 5000 ] 2>/dev/null &&
	   [ "$ch" -ge 52 ] 2>/dev/null && [ "$ch" -le 144 ] 2>/dev/null &&
	   [ ! -d /sys/module/rk915 ]; then
		ch=6
		freq=2437
	fi
	if [ "$freq" -ge 4900 ] 2>/dev/null; then
		band=a
	else
		band=g
	fi
	printf '%s %s\n' "$band" "$ch"
}

is_running() {
	[ -f "$RUN/hostapd.pid" ] || return 1
	pid=$(cat "$RUN/hostapd.pid" 2>/dev/null)
	[ -n "$pid" ] && kill -0 "$pid" 2>/dev/null
}

stop_all() {
	if [ -S "$RUN/hostapd/ap0" ]; then
		"$HOSTAPD_CLI" -p "$RUN/hostapd" -i "$AP_IF" terminate >/dev/null 2>&1 || true
	fi
	if [ -f "$RUN/hostapd.pid" ]; then
		pid=$(cat "$RUN/hostapd.pid" 2>/dev/null)
		[ -n "$pid" ] && kill "$pid" 2>/dev/null || true
	fi
	if [ -f "$RUN/dnsmasq.pid" ]; then
		pid=$(cat "$RUN/dnsmasq.pid" 2>/dev/null)
		[ -n "$pid" ] && kill "$pid" 2>/dev/null || true
	fi
	i=0
	while [ "$i" -lt 10 ] && { [ -f "$RUN/hostapd.pid" ] || [ -f "$RUN/dnsmasq.pid" ]; }; do
		sleep 0.1
		i=$((i + 1))
	done
	"$IP" link set "$AP_IF" down 2>/dev/null || true
	"$IW" dev "$AP_IF" del 2>/dev/null || true
	rm -rf "$RUN"
}

start_ap() {
	read_config
	[ -n "$SSID" ] || { log "error SSID is empty"; return 1; }
	case "$SECURITY" in
		open) ;;
		wpa2|wpa2/wpa3) [ ${#PASSWORD} -ge 8 ] || { log "error password must be 8-63 characters"; return 1; } ;;
		*) log "error unsupported security"; return 1 ;;
	esac
	stop_all
	mkdir -p "$RUN/hostapd" || return 1
	chmod 700 "$RUN" "$RUN/hostapd"

	STA=$(station_iface)
	PHY=$(phy_for "$STA")
	[ -n "$PHY" ] || { log "error no WiFi phy for $STA"; stop_all; return 1; }

	if "$IW" dev "$AP_IF" info >/dev/null 2>&1; then
		"$IW" dev "$AP_IF" del >/dev/null 2>&1 || true
	fi
	if ! "$IW" phy "phy$PHY" interface add "$AP_IF" type __ap >/dev/null 2>&1; then
		log "error could not create $AP_IF on phy$PHY"
		stop_all
		return 1
	fi
	"$IP" link set "$AP_IF" up
	"$IP" addr flush dev "$AP_IF" 2>/dev/null || true
	"$IP" addr add "$AP_CIDR" dev "$AP_IF"
	"$NMCLI" device set "$AP_IF" managed no >/dev/null 2>&1 || true

	set -- $(channel_for "$STA")
	BAND=$1
	CHANNEL=$2
	{
		printf 'interface=%s\n' "$AP_IF"
		printf 'driver=nl80211\n'
		printf 'ctrl_interface=%s\n' "$RUN/hostapd"
		printf 'ctrl_interface_group=0\n'
		printf 'ssid=%s\n' "$SSID"
		printf 'hw_mode=%s\n' "$BAND"
		printf 'channel=%s\n' "$CHANNEL"
		printf 'ieee80211n=1\n'
		printf 'wmm_enabled=1\n'
		printf 'auth_algs=1\n'
		printf 'max_num_sta=16\n'
		printf 'ap_isolate=0\n'
		case "$SECURITY" in
			open) printf 'wpa=0\n' ;;
			wpa2)
				printf 'wpa=2\nwpa_key_mgmt=WPA-PSK\nwpa_pairwise=CCMP\nrsn_pairwise=CCMP\n'
				printf 'wpa_passphrase=%s\n' "$PASSWORD"
				;;
			wpa2/wpa3)
				printf 'wpa=2\nwpa_key_mgmt=WPA-PSK SAE\nwpa_pairwise=CCMP\nrsn_pairwise=CCMP\n'
				printf 'ieee80211w=1\nsae_require_mfp=1\n'
				printf 'wpa_passphrase=%s\n' "$PASSWORD"
				;;
		esac
	} > "$RUN/hostapd.conf" || { stop_all; return 1; }

	{
		printf 'port=0\n'
		printf 'interface=%s\n' "$AP_IF"
		printf 'bind-interfaces\n'
		printf 'dhcp-range=10.42.0.10,10.42.0.100,255.255.255.0,12h\n'
		printf 'dhcp-option=3,%s\n' "$AP_IP"
		printf 'dhcp-leasefile=%s/dnsmasq.leases\n' "$RUN"
		printf 'pid-file=%s/dnsmasq.pid\n' "$RUN"
		printf 'user=root\n'
		printf 'no-resolv\nno-hosts\n'
		printf 'log-facility=%s/dnsmasq.log\n' "$RUN"
	} > "$RUN/dnsmasq.conf" || { stop_all; return 1; }

	"$DNSMASQ" --conf-file="$RUN/dnsmasq.conf" >/dev/null 2>&1 || {
		log "error dnsmasq failed"
		stop_all
		return 1
	}
	"$HOSTAPD" -B -P "$RUN/hostapd.pid" "$RUN/hostapd.conf" >"$RUN/hostapd.log" 2>&1 || {
		log "error hostapd failed"
		stop_all
		return 1
	}
	i=0
	while [ "$i" -lt 30 ]; do
		if is_running && "$HOSTAPD_CLI" -p "$RUN/hostapd" -i "$AP_IF" ping >/dev/null 2>&1; then
			printf 'enabled=1\niface=%s\nssid=%s\nsecurity=%s\n' "$AP_IF" "$SSID" "$SECURITY"
			return 0
		fi
		sleep 0.2
		i=$((i + 1))
	done
	log "error hostapd did not become ready"
	[ -f "$RUN/hostapd.log" ] && tail -n 5 "$RUN/hostapd.log" >&2
	stop_all
	return 1
}

print_status() {
	read_config
	if is_running; then
		n=$("$0" clients 2>/dev/null | grep -c . || true)
		printf 'enabled=1\niface=%s\nip=%s\nssid=%s\nsecurity=%s\nclients=%s\n' \
			"$AP_IF" "$AP_IP" "$SSID" "$SECURITY" "$n"
	else
		printf 'enabled=0\niface=%s\nip=%s\nssid=%s\nsecurity=%s\nclients=0\n' \
			"$AP_IF" "$AP_IP" "$SSID" "$SECURITY"
	fi
}

print_clients() {
	is_running || return 0
	"$HOSTAPD_CLI" -p "$RUN/hostapd" -i "$AP_IF" all_sta 2>/dev/null | awk '
		function flush() {
			if (mac != "")
				print mac "\t" sig "\t" rx "\t" tx "\t" conn
			mac = ""
			sig = "-"; rx = 0; tx = 0; conn = "-"
		}
		BEGIN { flush() }
		/^[0-9a-fA-F][0-9a-fA-F]:/ {
			flush()
			mac = tolower($1)
			next
		}
		/^signal=/ { sig = substr($0, 8) }
		/^rx_bytes=/ { rx = substr($0, 10) }
		/^tx_bytes=/ { tx = substr($0, 10) }
		/^connected_time=/ { conn = substr($0, 16) }
		END { flush() }
	' | while IFS="$(printf '\t')" read -r mac sig rx tx conn; do
		[ -n "$mac" ] || continue
		ip=$(awk -v m="$mac" 'tolower($2)==m {print $3; exit}' "$RUN/dnsmasq.leases" 2>/dev/null)
		host=$(awk -v m="$mac" 'tolower($2)==m {print $4; exit}' "$RUN/dnsmasq.leases" 2>/dev/null)
		[ -n "${ip:-}" ] || ip=$("$IP" neigh show dev "$AP_IF" 2>/dev/null |
			awk -v m="$mac" 'tolower($3)==m {print $1; exit}')
		[ -n "${host:-}" ] && [ "$host" != "*" ] || host=-
		printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$mac" "${ip:--}" "$host" "$sig" "$rx" "$tx"
	done
}

case "${1:-status}" in
	status) print_status ;;
	config)
		read_config
		printf 'ssid=%s\npassword=%s\nsecurity=%s\n' "$SSID" "$PASSWORD" "$SECURITY"
		;;
	save)
		[ $# -eq 4 ] || { log "usage: save SSID PASSWORD SECURITY"; exit 2; }
		running=0; is_running && running=1
		write_config "$2" "$3" "$4" || { log "error invalid hotspot settings"; exit 1; }
		if [ "$running" = 1 ]; then
			stop_all
			start_ap >/dev/null || exit 1
		fi
		printf 'saved=1\n'
		;;
	start) start_ap ;;
	stop) stop_all; printf 'enabled=0\n' ;;
	clients) print_clients ;;
	kick)
		[ $# -eq 2 ] || { log "usage: kick MAC"; exit 2; }
		mac=$(printf '%s' "$2" | tr A-Z a-z)
		case "$mac" in
			[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]) ;;
			*) log "error invalid MAC"; exit 2 ;;
		esac
		is_running || { log "error hotspot is not running"; exit 1; }
		if ! "$HOSTAPD_CLI" -p "$RUN/hostapd" -i "$AP_IF" all_sta 2>/dev/null | grep -qi "^$mac$"; then
			log "error client is not connected"
			exit 1
		fi
		if ! "$HOSTAPD_CLI" -p "$RUN/hostapd" -i "$AP_IF" deauthenticate "$mac" >/dev/null 2>&1; then
			log "error could not kick client"
			exit 1
		fi
		"$HOSTAPD_CLI" -p "$RUN/hostapd" -i "$AP_IF" disassociate "$mac" >/dev/null 2>&1 || true
		printf 'kicked=%s\n' "$mac"
		;;
	*)
		cat >&2 <<'USAGE'
usage: hotspot-manager.sh status|config|save SSID PASSWORD SECURITY|start|stop|clients|kick MAC
USAGE
		exit 2
		;;
esac
