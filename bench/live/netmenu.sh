#!/usr/bin/env bash
set -u

export LC_ALL=C LANG=C LANGUAGE=C
export TERM=${TERM:-linux}
case "$TERM" in dumb|unknown|"") export TERM=linux ;; esac

COLLECTOR_URL="${COLLECTOR_URL:-}"
NETLOG="${NETLOG:-/tmp/netmenu.log}"
SCAN_TRIES="${SCAN_TRIES:-12}"
SCAN_WAIT="${SCAN_WAIT:-2}"

say() { printf '%s\n' "$*" >&2; }
log() { printf '%s netmenu %s\n' "$(date -u +%H:%M:%SZ)" "$*" >>"$NETLOG" 2>/dev/null; }
saylog() { log "$*"; say "$*"; }

tty_fix() { [ -t 0 ] && stty sane 2>/dev/null; return 0; }
tty_fix

have_whiptail=0
command -v whiptail >/dev/null 2>&1 && have_whiptail=1
if [ "${REFBENCH_MENU:-}" = plain ]; then have_whiptail=0; fi
if [ ! -t 0 ]; then have_whiptail=0; fi
log "menu: whiptail=$have_whiptail (tty=$([ -t 0 ] && echo yes || echo no), TERM=$TERM, REFBENCH_MENU=${REFBENCH_MENU:-unset})"

tty_echo() { printf '%s\n' "$*" >&2; }
tty_echo "(log: $NETLOG)" 2>/dev/null || true

plain_pick() {
    local title=$1; shift
    tty_echo ""
    tty_echo "$title"
    local i=0 keys=() labels=()
    while IFS=$'\t' read -r k l; do
        [ -n "$k" ] || continue
        keys+=("$k"); labels+=("$l")
        tty_echo "  $((i + 1))) $l"
        i=$((i + 1))
    done
    tty_echo ""
    while :; do
        printf 'number (or Enter for the first): ' >&2
        read -r n </dev/tty || return 1
        [ -z "$n" ] && n=1
        case "$n" in ''|*[!0-9]*) tty_echo "not a number, try again"; continue ;; esac
        [ "$n" -ge 1 ] && [ "$n" -le "$i" ] && { printf '%s' "${keys[$((n - 1))]}"; return 0; }
        tty_echo "out of range"
    done
}

ask_text() {
    local v=""
    if [ "$have_whiptail" = 1 ]; then
        v=$(whiptail --title "refbench live" --inputbox "$1" 10 72 "" </dev/tty 3>&1 1>&2 2>&3)
        tty_fix; printf '%s' "$v"
    else
        printf '%s: ' "$1" >&2
        read -r v </dev/tty && printf '%s' "$v"
    fi
}

ask_secret() {
    local v=""
    if [ "$have_whiptail" = 1 ]; then
        v=$(whiptail --title "refbench live" --passwordbox "$1" 10 72 "" </dev/tty 3>&1 1>&2 2>&3)
        tty_fix; printf '%s' "$v"
    else
        printf '%s: ' "$1" >&2
        read -rs v </dev/tty && printf '\n' >&2 && printf '%s' "$v"
        tty_fix
    fi
}

ask_yes() {
    local rc=1
    if [ "$have_whiptail" = 1 ]; then
        whiptail --title "refbench live" --yesno "$1" 14 78 </dev/tty 3>&1 1>&2 2>&3
        rc=$?
        tty_fix
        [ "$rc" -eq 0 ]
    else
        tty_echo "$1"
        printf 'yes/no (Enter = yes): ' >&2
        read -r a </dev/tty
        case "${a:-yes}" in y|Y|yes|YES|"") return 0 ;; *) return 1 ;; esac
    fi
}

SELF=$(cd "$(dirname "$0")" && pwd)
BUNDLE=${BUNDLE:-$SELF}
[ -f "$BUNDLE/scripts/http.sh" ] || BUNDLE=$SELF
collector_ok() {
    [ -n "$COLLECTOR_URL" ] || return 0
    log "collector: GET $COLLECTOR_URL/health"
    host=$(printf '%s' "$COLLECTOR_URL" | sed 's|^[a-z]*://||; s|/.*$||; s|:.*$||')
    ip=$(getent hosts "$host" 2>/dev/null | awk '{print $1; exit}')
    if [ -z "$ip" ]; then
        log "collector: the name $host does not resolve (resolv.conf: $(tr '\n' ' ' </etc/resolv.conf 2>/dev/null | cut -c1-120))"
        if [ -w /etc/resolv.conf ]; then
            cp /etc/resolv.conf /tmp/resolv.conf.before 2>/dev/null || true
            printf 'nameserver 1.1.1.1\nnameserver 9.9.9.9\n' >> /etc/resolv.conf
            ip=$(getent hosts "$host" 2>/dev/null | awk '{print $1; exit}')
            if [ -n "$ip" ]; then
                log "collector: resolved via fallback resolver 1.1.1.1 - the network provided none (see diag: resolv.conf)"
            else
                log "collector: still does not resolve with 1.1.1.1 - the network has no working DNS"
            fi
        fi
    fi
    if [ -n "$ip" ]; then
        log "collector: $host resolves to $ip"
    fi
    code=$(sh "$BUNDLE/scripts/http.sh" --get "$COLLECTOR_URL/health" --timeout 8 --body /dev/null 2>>"$NETLOG" || echo 000)
    case "$code" in
        2??) log "collector: answered ($code)"; return 0 ;;
        000) log "collector: no answer (see the line above: name, route, or no client - http.sh says which)"; return 1 ;;
        *)   log "collector: answered with $code"; return 1 ;;
    esac
}

diag_net() {
    {
        echo "### network diagnostics $(date -u +%Y-%m-%dT%H:%M:%SZ)"
        echo "--- uname"; uname -a
        echo "--- nmcli"; command -v nmcli || echo "nmcli is NOT installed"
        nmcli --version 2>&1 | sed 's/^/  /'
        echo "--- nmcli general status"; nmcli general status 2>&1 | sed 's/^/  /'
        echo "--- nmcli radio"; nmcli radio 2>&1 | sed 's/^/  /'
        echo "--- nmcli device status"; nmcli device status 2>&1 | sed 's/^/  /'
        echo "--- nmcli device show (wifi)"; nmcli device show 2>&1 | grep -iE "^GENERAL\.(DEVICE|TYPE|STATE|HWADDR|CONNECTION)|^GENERAL\.STATE|^WIFI" | sed 's/^/  /'
        echo "--- rfkill"; rfkill list 2>&1 | sed 's/^/  /'
        echo "--- ip -br link"; ip -br link 2>&1 | sed 's/^/  /'
        echo "--- /sys/class/net"; ls -1 /sys/class/net 2>&1 | sed 's/^/  /'
        for n in /sys/class/net/*; do
            [ -e "$n/wireless" ] || [ -e "$n/phy80211" ] || continue
            echo "--- wireless: $(basename "$n")"; readlink -f "$n/device" 2>/dev/null | sed 's/^/  /'
            cat "$n/operstate" 2>/dev/null | sed 's/^/  operstate: /'
        done
        echo "--- lspci (net)"; lspci 2>/dev/null | grep -iE "network|wireless|ethernet" | sed 's/^/  /'
        echo "--- kernel: wireless / firmware"; dmesg 2>/dev/null | grep -iE "iwlwifi|iwl_mvm|firmware|cfg80211|ath1|rtw|mt76|brcm" | tail -40 | sed 's/^/  /'
        echo "--- firmware files present"; ls /lib/firmware 2>/dev/null | grep -icE "iwlwifi|ath10k|rtw" | sed 's|^|  matching images: |'
        echo "--- NetworkManager service"; systemctl is-active NetworkManager 2>&1 | sed 's/^/  /'; systemctl is-enabled NetworkManager 2>&1 | sed 's/^/  /'
        echo "--- wpa_supplicant"; systemctl is-active wpa_supplicant 2>&1 | sed 's/^/  /'
        echo "--- modules"; lsmod 2>/dev/null | grep -iE "iwlwifi|cfg80211|mac80211|ath|rtw|mt76" | sed 's/^/  /'
        echo "--- loaded driver for each wireless device"; for n in /sys/class/net/*; do [ -e "$n/wireless" ] || [ -e "$n/phy80211" ] || continue; d=$(basename "$(readlink -f "$n/device/driver" 2>/dev/null)"); echo "  $(basename "$n") -> ${d:-no driver bound}"; done
        echo "### end diagnostics"
    } >>"$NETLOG" 2>&1
}

names=(); signals=(); secs=(); SCAN_COUNT=0; FOUND=0
split_fields() {
    FIELDS=()
    local cur="" esc=0 i c
    for ((i = 0; i < ${#1}; i++)); do
        c=${1:i:1}
        if [ "$esc" = 1 ]; then
            case "$c" in
                "\\"|:) cur+="$c" ;;
                *)       cur+="\\$c" ;;
            esac
            esc=0
        elif [ "$c" = "\\" ]; then esc=1
        elif [ "$c" = ":" ]; then FIELDS+=("$cur"); cur=""
        else cur+="$c"
        fi
    done
    FIELDS+=("$cur")
}

scan_once() {
    names=(); signals=(); secs=()
    local raw line
    raw=$(nmcli -t -f SSID,SIGNAL,SECURITY device wifi list 2>&1)
    log "scan: nmcli returned $(printf '%s\n' "$raw" | grep -c .) lines; first: $(printf '%s\n' "$raw" | head -3 | tr '\n' '|')"
    while IFS= read -r line; do
        case "$line" in
            Error:*|Warning:*) log "scan: nmcli says: $line"; continue ;;
        esac
        [ -n "$line" ] || continue
        split_fields "$line"
        local name=${FIELDS[0]:-} signal=${FIELDS[1]:-} sec=${FIELDS[2]:-}
        [ -n "$name" ] || continue
        [ "$name" = "--" ] && continue
        case "$signal" in ''|*[!0-9]*) continue ;; esac
        local known=""
        for i in "${!names[@]}"; do [ "${names[$i]}" = "$name" ] && known=$i && break; done
        if [ -n "$known" ]; then
            [ "$signal" -gt "${signals[$known]}" ] && signals[$known]=$signal
        else
            names+=("$name"); signals+=("$signal")
            [ -z "$sec" ] && sec="open"
            secs+=("$sec")
        fi
    done < <(printf '%s\n' "$raw")
    SCAN_COUNT=${#names[@]}
}

scan_until_found() {
    local attempt=0
    nmcli radio wifi on >/dev/null 2>&1 || true
    rfkill unblock wifi >/dev/null 2>&1 || true
    FOUND=0
    while [ "$attempt" -lt "$SCAN_TRIES" ]; do
        attempt=$((attempt + 1))
        scan_once
        FOUND=$SCAN_COUNT
        log "scan: attempt $attempt/$SCAN_TRIES saw $FOUND network(s)"
        [ "$FOUND" -gt 0 ] && return 0
        tty_echo "scanning for networks... ($attempt/$SCAN_TRIES)"
        nmcli device wifi rescan >/dev/null 2>&1 || true
        sleep "$SCAN_WAIT"
    done
    diag_net
    return 1
}

wifi_dev=$(nmcli -t -f DEVICE,TYPE device 2>/dev/null | awk -F: '$2=="wifi"{print $1; exit}')
log "wifi device: ${wifi_dev:-none}"
if nmcli -t -f DEVICE,TYPE,STATE device 2>/dev/null | awk -F: '$2=="ethernet" && $3=="connected"{found=1} END{exit !found}'; then
    if collector_ok; then
        say "network: cable, the collector answered"
        exit 0
    fi
    say "network: cable, but the collector did not answer - continuing, the capture will also go to the USB"
fi

while :; do
    scan_until_found || true
    found=$FOUND
    log "menu: $found network(s) on offer, wifi device ${wifi_dev:-none}"
    args=()
    for i in "${!names[@]}"; do
        tag=""
        [ "${signals[$i]}" -ge 70 ] && tag="***"
        [ "${signals[$i]}" -lt 40 ] && tag=".  "
        label=$(printf '%s %-32.32s %4s%%  %s' "$tag" "${names[$i]}" "${signals[$i]}" "${secs[$i]}")
        args+=("$((i + 1))" "$label")
    done
    args+=("t" "Type the network name (hidden)")
    args+=("o" "Stay offline - measure anyway, save the capture on the USB")
    [ "${#names[@]}" -eq 0 ] && args+=("r" "Rescan (no network was found: see the log)")

    header="Which network should this laptop use?"
    if [ "${#names[@]}" -gt 0 ]; then
        header="$header

$found network(s) found, strongest first.  *** strong   . weak"
    else
        header="$header

No Wi-Fi network was found after $SCAN_TRIES scans.
Wifi device: ${wifi_dev:-none detected}
The reason is in the log: $NETLOG
You can still type a hidden name, or stay offline and measure anyway."
    fi

    if [ "$have_whiptail" = 1 ]; then
        choice=$(whiptail --title "refbench live - network" --cancel-button "Offline" \
            --menu "$header" 26 88 16 "${args[@]}" </dev/tty 3>&1 1>&2 2>&3) || choice="o"
        tty_fix
    else
        tabbed=()
        for ((k = 0; k < ${#args[@]}; k += 2)); do tabbed+=("${args[$k]}"$'\t'"${args[$((k + 1))]}"); done
        choice=$(printf '%s\n' "${tabbed[@]}" | plain_pick "$header")
        choice=${choice:-o}
    fi
    log "menu: choice=$choice"

    [ "$choice" = "o" ] && { say "network: offline by choice"; exit 10; }
    [ "$choice" = "r" ] && { log "menu: rescan asked for"; continue; }

    if [ "$choice" = "t" ]; then
        ssid=$(ask_text "Network name (SSID):") || continue
        sec=""
    else
        case "$choice" in ''|*[!0-9]*) log "menu: unexpected choice '$choice'"; continue ;; esac
        idx=$((choice - 1))
        ssid="${names[$idx]:-}"
        sec="${secs[$idx]:-}"
    fi
    [ -n "${ssid:-}" ] || { say "network: no name given"; continue; }

    log "connect: ssid='$ssid' security='${sec:-unknown}' device='${wifi_dev:-auto}'"
    err=""
    if [ "$sec" = "open" ]; then
        err=$(nmcli device wifi connect "$ssid" ${wifi_dev:+ifname "$wifi_dev"} 2>&1) || true
    else
        psk=$(ask_secret "Password for \"$ssid\" (empty if the network is open):") || continue
        if [ -n "${psk:-}" ]; then
            err=$(nmcli device wifi connect "$ssid" password "$psk" ${wifi_dev:+ifname "$wifi_dev"} 2>&1) || true
        else
            err=$(nmcli device wifi connect "$ssid" ${wifi_dev:+ifname "$wifi_dev"} 2>&1) || true
        fi
        unset psk
    fi
    [ -n "$err" ] && { log "connect: nmcli said: $err"; say "   nmcli: $err"; }
    log "connect: nmcli device status now: $(nmcli -t -f DEVICE,STATE device 2>/dev/null | tr '\n' ' ')"

    if collector_ok; then
        say "network: $ssid, the collector answered"
        exit 0
    fi

    state=$(nmcli -t -f GENERAL.STATE device show "$(nmcli -t -f DEVICE,TYPE,STATE device | awk -F: '$2=="wifi" && $3!="connected"{print $1; exit}')" 2>/dev/null | head -3)
    log "connect: state after attempt: ${state:-unknown}"
    if ! ask_yes "Joined \"$ssid\" but the collector did not answer.
$state

Try another network? (No = measure anyway and save the capture on the USB)"; then
        say "network: $ssid, collector unreachable - continuing offline"
        exit 10
    fi
done
