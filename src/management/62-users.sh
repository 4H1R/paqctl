#═══════════════════════════════════════════════════════════════════════
# Users, VPN outbounds and routing (paqet server, multi-user mode)
#═══════════════════════════════════════════════════════════════════════

_access_require_server() {
    _load_settings
    if [ "${BACKEND:-paqet}" != "paqet" ] || [ "${ROLE:-}" != "server" ]; then
        log_error "Users and routing are for a paqet server."
        return 1
    fi
    if ! "$INSTALL_DIR/bin/paqet" check --help &>/dev/null; then
        log_error "This paqet build has no multi-user support. Update it first: sudo paqctl update"
        return 1
    fi
}

# Validate the config as paqet will load it
_access_validate() {
    local out
    if ! out=$("$INSTALL_DIR/bin/paqet" check -q -c "$INSTALL_DIR/config.yaml" 2>&1); then
        log_error "paqet rejected the configuration:"
        printf '%s\n' "$out" | sed 's/^/    /' >&2
        return 1
    fi
}

# Send SIGHUP: paqet reloads users, outbounds and rules without dropping
# anyone. Returns 1 if it is not running.
_access_signal_reload() {
    local pids p
    pids=$(pgrep -f "${INSTALL_DIR}/bin/paqet run -c ${INSTALL_DIR}/config.yaml" 2>/dev/null) || return 1
    for p in $pids; do kill -HUP "$p" 2>/dev/null || true; done
    return 0
}

# _access_apply BACKUP_DIR: write access_file into config.yaml, validate,
# then reload (or restart when switching between single-key and multi-user
# mode). On a validation failure the files in BACKUP_DIR are restored.
_access_apply() {
    local backup="$1" want_multi=false running_multi=false
    _access_sync_config || { log_error "Could not update config.yaml"; _access_restore "$backup"; return 1; }
    if ! _access_validate; then
        _access_restore "$backup"
        log_warn "Nothing was changed."
        return 1
    fi
    [ "$(_access_user_count)" -gt 0 ] && want_multi=true

    if ! is_paqet_running; then
        log_info "paqet is not running: the change applies when it starts."
        return 0
    fi
    # The running process is in the mode from before this change. (If a
    # restart was declined earlier, paqet refuses the reload and says so.)
    [ -n "$(ACCESS_USERS_FILE="$backup/users.yaml" _access_users)" ] && running_multi=true

    if [ "$want_multi" != "$running_multi" ]; then
        if [ "$want_multi" = true ]; then
            log_warn "Switching paqet to multi-user mode needs a restart: connected clients drop and reconnect on their own (about 10-15 seconds)."
        else
            log_warn "The last user is gone: switching back to single-key mode needs a restart."
        fi
        if ! _confirm "Restart paqet now?"; then
            log_info "Not restarted. Apply later with: sudo paqctl restart"
            return 0
        fi
        restart_paqet || return 1
        return 0
    fi

    # Proxies or VPN DNS servers may have changed: rebuild the egress guard
    # first, so a new outbound is reachable when paqet reloads
    local rc=0
    _egress_guard_apply || rc=$?
    [ "$rc" -eq 1 ] && log_warn "The egress guard could not be rebuilt (sudo paqctl doctor)."
    _access_signal_reload || { log_warn "Could not signal paqet; restart it: sudo paqctl restart"; return 1; }
    sleep 1
    if command -v journalctl &>/dev/null && [ -d /run/systemd/system ] &&
        journalctl -u paqctl.service --since "-5s" --no-pager 2>/dev/null | grep -q "reload failed"; then
        log_error "paqet refused the reload; the running configuration is unchanged:"
        journalctl -u paqctl.service --since "-5s" --no-pager -o cat 2>/dev/null | grep "reload failed" | tail -1 | sed 's/^/    /' >&2
        log_info "If it says a restart is needed: sudo paqctl restart"
        return 1
    fi
    log_success "Reloaded: users, outbounds and rules are live (nobody was disconnected)."
}

_access_backup() {
    local dir
    dir=$(mktemp -d "${INSTALL_DIR}/.access-backup.XXXXXX") || return 1
    local f
    for f in "$ACCESS_USERS_FILE" "$ACCESS_ROUTING_FILE" "$INSTALL_DIR/config.yaml"; do
        [ -f "$f" ] && cp -p "$f" "$dir/"
    done
    echo "$dir"
}

_access_restore() {
    local dir="$1" f
    [ -d "$dir" ] || return 0
    for f in users.yaml routing.yaml config.yaml; do
        if [ -f "$dir/$f" ]; then
            cp -p "$dir/$f" "$INSTALL_DIR/$f"
        elif [ "$f" != config.yaml ]; then
            rm -f "$INSTALL_DIR/$f"
        fi
    done
}

_access_done() { [ -d "${1:-}" ] && rm -rf "$1"; return 0; }

# _access_commit USERS VPNS: rewrite users.yaml and apply it; on any failure
# every file is as it was. "-" for USERS keeps the files (just apply).
_access_commit() {
    local backup rc=0
    backup=$(_access_backup) || return 1
    _access_routing_template
    if [ "$1" != "-" ] && ! _access_write_users "$1" "$2"; then
        _access_restore "$backup"
        rc=1
    elif ! _access_apply "$backup"; then
        rc=1
    fi
    _access_done "$backup"
    return $rc
}

_access_user_exists() { _access_users | cut -f1 | grep -qx "$1"; }
_access_user_line() { _access_users | awk -F'\t' -v n="$1" '$1 == n'; }

# _vpn_exit_ip [IFACE]: the public IP traffic leaves from, or nothing
_vpn_exit_ip() {
    curl -s --max-time 10 ${1:+--interface "$1"} https://api.ipify.org 2>/dev/null || true
}

_vpn_remove_iface() {
    systemctl disable --now "wg-quick@$1" 2>/dev/null || true
    rm -f "/etc/wireguard/$1.conf"
}

_access_outbound_exists() {
    local name="$1"
    case "$name" in direct|block) return 0 ;; esac
    _access_vpns | cut -f1 | grep -qx "$name" && return 0
    [ -f "$ACCESS_ROUTING_FILE" ] && grep -Eq "name:[[:space:]]*\"?${name}\"?([,}[:space:]]|$)" "$ACCESS_ROUTING_FILE" && return 0
    return 1
}

_access_routing_template() {
    [ -f "$ACCESS_ROUTING_FILE" ] && return 0
    (umask 077; cat > "$ACCESS_ROUTING_FILE" << 'EOF'
# Your own outbounds and routing rules for paqet (multi-user mode).
# Users and VPN outbounds are in users.yaml and are managed by paqctl.
# After editing, apply with: sudo paqctl reload   (or edit with: sudo paqctl access edit)
# Full reference: https://github.com/4H1R/paqet/blob/master/example/access.yaml.example
#
# Outbounds besides "direct", "block" and VPNs added with 'paqctl vpn add':
#   - {name: xray, type: socks5, addr: "127.0.0.1:10808", username: "{user}", password: "pw"}
#   - {name: office, type: http, addr: "10.0.0.5:3128"}
#   - {name: ip2, type: direct, source: "203.0.113.7"}
outbounds: []

# Rules, first match wins; unmatched connections use the user's outbound.
#   - {port: [25, 465, 587], outbound: block}
#   - {ip: [private], outbound: block}
#   - {users: [reza], domain: [".ir"], outbound: direct}
#   - {network: udp, port: 53, redirect: "9.9.9.9:53"}
rules: []
EOF
    )
}

#───────────────────────────────────────────────────────────────────────
# paqctl user
#───────────────────────────────────────────────────────────────────────

user_command() {
    local sub="${1:-list}"
    [ $# -gt 0 ] && shift
    case "$sub" in
        list|ls)        user_list "$@" ;;
        add)            user_add "$@" ;;
        del|delete|rm|remove) user_del "$@" ;;
        show)           user_show "$@" ;;
        set)            user_set "$@" ;;
        rekey)          user_rekey "$@" ;;
        *) log_error "Unknown: paqctl user $sub"; echo "  Usage: paqctl user [list | add NAME [--outbound OUT] | del NAME | show NAME | set NAME outbound=OUT | rekey NAME]" >&2; return 2 ;;
    esac
}

user_list() {
    _access_require_server || return 1
    local users
    users=$(_access_users)
    if [ "$JSON_OUTPUT" = true ]; then
        local first=true n k o
        printf '{"multi_user":%s,"users":[' "$( [ -n "$users" ] && echo true || echo false)"
        while IFS=$'\t' read -r n k o; do
            [ -n "$n" ] || continue
            $first || printf ','
            first=false
            printf '{"name":%s,"outbound":%s}' "$(_json_str "$n")" "$(_json_str "$o")"
        done <<< "$users"
        printf ']}\n'
        return 0
    fi
    _print_section "USERS"
    if [ -z "$users" ]; then
        echo "  No users: everyone uses the server key (single-key mode)."
        echo -e "  Add one with: ${BOLD}sudo paqctl user add NAME [--outbound OUTBOUND]${NC}"
        echo ""
        return 0
    fi
    printf "  ${BOLD}%-20s %-16s %s${NC}\n" "NAME" "OUTBOUND" "KEY"
    printf "  %-20s %-16s %s\n" "default" "direct" "(server key: your own clients)"
    local n k o
    while IFS=$'\t' read -r n k o; do
        [ -n "$n" ] && printf "  %-20s %-16s %s\n" "$n" "$o" "$(_mask_secret "$k")"
    done <<< "$users"
    echo ""
    echo -e "  ${DIM}Client string for a user: sudo paqctl user show NAME${NC}"
    echo ""
}

_user_parse_opts() { # sets _opt_outbound _opt_key _opt_ip _opt_qr; leaves positional in _opt_args
    _opt_outbound="" _opt_key="" _opt_ip="" _opt_qr=false _opt_args=()
    while [ $# -gt 0 ]; do
        case "$1" in
            --outbound|-o) [ -n "${2:-}" ] || { log_error "$1 needs a value"; return 2; }; _opt_outbound="$2"; shift 2 ;;
            --outbound=*) _opt_outbound="${1#*=}"; shift ;;
            --key) [ -n "${2:-}" ] || { log_error "--key needs a value"; return 2; }; _opt_key="$2"; shift 2 ;;
            --key=*) _opt_key="${1#*=}"; shift ;;
            --ip) [ -n "${2:-}" ] || { log_error "--ip needs a value"; return 2; }; _opt_ip="$2"; shift 2 ;;
            --ip=*) _opt_ip="${1#*=}"; shift ;;
            --qr) _opt_qr=true; shift ;;
            -*) log_error "Unknown option: $1"; return 2 ;;
            *) _opt_args+=("$1"); shift ;;
        esac
    done
}

user_add() {
    _user_parse_opts "$@" || return $?
    local name="${_opt_args[0]:-}"
    [ -n "$name" ] || { log_error "Usage: paqctl user add NAME [--outbound OUTBOUND] [--key KEY]"; return 2; }
    _access_valid_name "$name" || { log_error "Invalid name: $name (letters, digits, _ . -)"; return 2; }
    [ "$name" = "default" ] && { log_error "\"default\" is the server key's user; pick another name"; return 2; }
    _access_require_server || return 1
    if _access_user_exists "$name"; then
        log_error "User $name already exists (change it with: paqctl user set $name outbound=...)"
        return 1
    fi
    local out="${_opt_outbound:-direct}" key="$_opt_key"
    _access_outbound_exists "$out" || { log_error "No outbound named $out (see: sudo paqctl access show)"; return 1; }
    if [ -z "$key" ]; then
        key=$("$INSTALL_DIR/bin/paqet" secret 2>/dev/null) || { log_error "Could not generate a key"; return 1; }
    fi
    _access_valid_key "$key" || { log_error "Invalid key (8-128 characters: letters, digits, + / = _ . : @ -)"; return 2; }
    [ "$key" = "${ENCRYPTION_KEY:-}" ] && { log_error "That is the server key; each user needs their own"; return 2; }
    local block
    block=$(_current_kcp_block)
    if [ "${block:-aes}" != "aes-128-gcm" ]; then
        log_error "Users need the aes-128-gcm cipher (now: ${block:-aes}), which authenticates every packet."
        echo "  Switch first, then update your own clients to it too: sudo paqctl config set KCP_BLOCK=aes-128-gcm" >&2
        return 1
    fi

    _access_commit "$(_access_users; printf '%s\t%s\t%s\n' "$name" "$key" "$out")" "$(_access_vpns)" || return 1
    log_success "User $name added (outbound: $out)"
    local show_args=("$name")
    [ -n "$_opt_ip" ] && show_args+=(--ip "$_opt_ip")
    [ "$_opt_qr" = true ] && show_args+=(--qr)
    user_show "${show_args[@]}"
}

user_del() {
    local name="${1:-}"
    [ -n "$name" ] || { log_error "Usage: paqctl user del NAME"; return 2; }
    _access_require_server || return 1
    _access_user_exists "$name" || { log_error "No user named $name"; return 1; }
    _confirm "Remove user $name? Their connection is closed and their key stops working." || return 1
    _access_commit "$(_access_users | awk -F'\t' -v n="$name" '$1 != n')" "$(_access_vpns)" || return 1
    log_success "User $name removed"
}

user_set() {
    local name="${1:-}" kv="${2:-}"
    if [ -z "$name" ] || [[ "$kv" != outbound=* ]]; then
        log_error "Usage: paqctl user set NAME outbound=OUTBOUND"
        return 2
    fi
    _access_require_server || return 1
    _access_user_exists "$name" || { log_error "No user named $name"; return 1; }
    local out="${kv#outbound=}"
    _access_outbound_exists "$out" || { log_error "No outbound named $out"; return 1; }
    _access_commit "$(_access_users | awk -F'\t' -v OFS='\t' -v n="$name" -v o="$out" '$1 == n { $3 = o } { print }')" "$(_access_vpns)" || return 1
    log_success "User $name now uses outbound $out"
}

user_rekey() {
    local name="${1:-}"
    [ -n "$name" ] || { log_error "Usage: paqctl user rekey NAME"; return 2; }
    _access_require_server || return 1
    _access_user_exists "$name" || { log_error "No user named $name"; return 1; }
    _confirm "Give $name a new key? Their current key stops working now." || return 1
    local key
    key=$("$INSTALL_DIR/bin/paqet" secret 2>/dev/null) || { log_error "Could not generate a key"; return 1; }
    _access_commit "$(_access_users | awk -F'\t' -v OFS='\t' -v n="$name" -v k="$key" '$1 == n { $2 = k } { print }')" "$(_access_vpns)" || return 1
    log_success "New key for $name"
    user_show "$name"
}

user_show() {
    _user_parse_opts "$@" || return $?
    local name="${_opt_args[0]:-}"
    [ -n "$name" ] || { log_error "Usage: paqctl user show NAME [--ip ADDR] [--qr]"; return 2; }
    _access_require_server || return 1
    local line key out
    line=$(_access_user_line "$name")
    [ -n "$line" ] || { log_error "No user named $name"; return 1; }
    IFS=$'\t' read -r _ key out <<< "$line"
    local host uri block
    host=$(_export_host "$_opt_ip") || { log_error "Could not determine the server address. Pass it: --ip <address>"; return 1; }
    uri=$(ENCRYPTION_KEY="$key" _build_export_uri "$host") || return 1
    block=$(_current_kcp_block); block="${block:-aes}"
    if [ "$JSON_OUTPUT" = true ]; then
        printf '{"name":%s,"outbound":%s,"host":%s,"port":%s,"block":%s,"key":%s,"uri":%s}\n' \
            "$(_json_str "$name")" "$(_json_str "$out")" "$(_json_str "$host")" "$(_json_num "${LISTEN_PORT:-8443}")" \
            "$(_json_str "$block")" "$(_json_str "$key")" "$(_json_str "$uri")"
        return 0
    fi
    _print_section "USER: $name"
    echo -e "  Server:     ${BOLD}${host}:${LISTEN_PORT:-8443}${NC}"
    echo -e "  Cipher:     ${BOLD}${block}${NC}"
    echo -e "  Key:        ${BOLD}${key}${NC}"
    echo -e "  MTU:        ${KCP_MTU:-1350}"
    echo -e "  Leaves via: ${out}"
    echo ""
    echo -e "  paqctl client string:"
    echo -e "  ${GREEN}${uri}${NC}"
    if [ "$_opt_qr" = true ] && command -v qrencode &>/dev/null; then
        qrencode -t ansiutf8 "$uri"
    fi
    echo ""
    echo -e "  ${YELLOW}⚠ The key is $name's password: send it privately. The client must use cipher ${block}.${NC}"
    echo ""
}

#───────────────────────────────────────────────────────────────────────
# paqctl vpn: WireGuard interfaces (Proton and other providers) as outbounds
#───────────────────────────────────────────────────────────────────────

vpn_command() {
    local sub="${1:-list}"
    [ $# -gt 0 ] && shift
    case "$sub" in
        list|ls) vpn_list ;;
        add)     vpn_add "$@" ;;
        del|delete|rm|remove) vpn_del "$@" ;;
        test)    vpn_test "$@" ;;
        *) log_error "Unknown: paqctl vpn $sub"; echo "  Usage: paqctl vpn [list | add NAME FILE.conf | del NAME | test NAME]" >&2; return 2 ;;
    esac
}

# _vpn_prepare_conf IN OUT -> prints the DNS server it removed (first IPv4)
# Table = off: the tunnel carries only what paqet sends into it, never the
# server's own traffic. DNS lines are dropped so wg-quick leaves the host
# resolver alone; paqet resolves through the VPN's DNS server instead.
# PersistentKeepalive keeps the NAT mapping, and so the tunnel, alive.
_vpn_prepare_conf() {
    local in="$1" out="$2" dns
    dns=$(awk -F= 'tolower($1) ~ /^[[:space:]]*dns[[:space:]]*$/ {
            n = split($2, a, ","); for (i = 1; i <= n; i++) { gsub(/[[:space:]]/, "", a[i]); if (a[i] ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) { print a[i]; exit } } }' "$in")
    awk '
        function close_section() {
            if (sect == "interface" && !table) { print "Table = off"; table = 1 }
            if (sect == "peer" && !keepalive) print "PersistentKeepalive = 25"
        }
        /^[[:space:]]*\[/ {
            close_section()
            sect = tolower($0); gsub(/[][[:space:]]/, "", sect); keepalive = 0
            print; next
        }
        tolower($0) ~ /^[[:space:]]*(dns|table)[[:space:]]*=/ { next }
        tolower($0) ~ /^[[:space:]]*persistentkeepalive[[:space:]]*=/ { keepalive = 1 }
        { print }
        END { close_section() }
    ' "$in" > "$out"
    echo "$dns"
}

vpn_add() {
    local name="${1:-}" file="${2:-}"
    if [ -z "$name" ] || [ -z "$file" ]; then
        log_error "Usage: paqctl vpn add NAME FILE.conf   (a WireGuard config, e.g. from Proton)"
        return 2
    fi
    _access_valid_iface "$name" || { log_error "Invalid name: $name (lowercase, digits, -, at most 15)"; return 2; }
    case "$name" in direct|block) log_error "$name is reserved"; return 2 ;; esac
    [ -f "$file" ] || { log_error "No such file: $file"; return 1; }
    grep -qi '^[[:space:]]*\[interface\]' "$file" && grep -qi '^[[:space:]]*\[peer\]' "$file" ||
        { log_error "$file does not look like a WireGuard config ([Interface] and [Peer])"; return 1; }
    _access_require_server || return 1
    if _access_outbound_exists "$name"; then log_error "An outbound named $name already exists"; return 1; fi
    if [ -e "/etc/wireguard/$name.conf" ]; then log_error "/etc/wireguard/$name.conf already exists"; return 1; fi
    if ! command -v wg-quick &>/dev/null; then
        log_info "Installing wireguard-tools..."
        install_package wireguard-tools || { log_error "Could not install wireguard-tools"; return 1; }
    fi

    mkdir -p /etc/wireguard && chmod 700 /etc/wireguard
    local dns
    dns=$(_vpn_prepare_conf "$file" "/etc/wireguard/$name.conf")
    chmod 600 "/etc/wireguard/$name.conf"
    log_info "Starting WireGuard interface $name (Table = off: this server's own traffic is not affected)..."
    if ! systemctl enable --now "wg-quick@$name" 2>/dev/null; then
        log_error "wg-quick@$name failed to start: journalctl -u wg-quick@$name"
        _vpn_remove_iface "$name"
        return 1
    fi
    local direct_ip vpn_ip
    direct_ip=$(_vpn_exit_ip)
    vpn_ip=$(_vpn_exit_ip "$name")
    if [ -z "$vpn_ip" ]; then
        log_warn "No answer through $name yet (handshake may still be in progress). Check later: sudo paqctl vpn test $name"
    elif [ "$vpn_ip" = "$direct_ip" ]; then
        log_error "Traffic through $name leaves from this server's own IP ($vpn_ip): not using it"
        _vpn_remove_iface "$name"
        return 1
    else
        log_success "$name works: exit IP $vpn_ip (this server: ${direct_ip:-unknown})"
    fi

    _access_commit "$(_access_users)" "$(_access_vpns; printf '%s\t%s\t%s\n' "$name" "$name" "${dns:+$dns:53}")" || return 1
    log_success "Outbound $name added${dns:+ (DNS through the VPN: $dns)}"
    echo -e "  Send users through it: ${BOLD}sudo paqctl user add NAME --outbound $name${NC}"
    echo -e "                     or: ${BOLD}sudo paqctl user set NAME outbound=$name${NC}"
}

vpn_del() {
    local name="${1:-}"
    [ -n "$name" ] || { log_error "Usage: paqctl vpn del NAME"; return 2; }
    _access_require_server || return 1
    _access_vpns | cut -f1 | grep -qx "$name" || { log_error "No VPN outbound named $name"; return 1; }
    local users
    users=$(_access_users | awk -F'\t' -v o="$name" '$3 == o { print $1 }' | tr '\n' ' ')
    if [ -n "$users" ]; then
        log_error "Still used by: $users— move them first: paqctl user set NAME outbound=direct"
        return 1
    fi
    if [ -f "$ACCESS_ROUTING_FILE" ] && grep -Eq "outbound:[[:space:]]*\"?${name}\"?([,}[:space:]]|$)" "$ACCESS_ROUTING_FILE"; then
        log_error "routing.yaml still refers to $name: edit it first (sudo paqctl access edit)"
        return 1
    fi
    _confirm "Remove VPN outbound $name and stop its WireGuard interface?" || return 1
    _access_commit "$(_access_users)" "$(_access_vpns | awk -F'\t' -v n="$name" '$1 != n')" || return 1
    _vpn_remove_iface "$name"
    log_success "VPN outbound $name removed"
}

vpn_list() {
    _access_require_server || return 1
    local vpns n i d state ip
    vpns=$(_access_vpns)
    _print_section "VPN OUTBOUNDS"
    if [ -z "$vpns" ]; then
        echo "  None. Add a WireGuard config (e.g. from Proton): sudo paqctl vpn add proton /path/to/proton.conf"
        echo ""
        return 0
    fi
    while IFS=$'\t' read -r n i d; do
        [ -n "$n" ] || continue
        state="down"
        ip link show "$i" &>/dev/null && state="up"
        printf "  %-14s interface %-14s %-5s dns %s\n" "$n" "$i" "$state" "${d:-(server resolver)}"
    done <<< "$vpns"
    echo ""
    echo -e "  ${DIM}Check an exit IP: sudo paqctl vpn test NAME${NC}"
    echo ""
}

vpn_test() {
    local name="${1:-}"
    [ -n "$name" ] || { log_error "Usage: paqctl vpn test NAME"; return 2; }
    _access_require_server || return 1
    local line iface
    line=$(_access_vpns | awk -F'\t' -v n="$name" '$1 == n')
    [ -n "$line" ] || { log_error "No VPN outbound named $name"; return 1; }
    iface=$(cut -f2 <<< "$line")
    local hs
    hs=$(wg show "$iface" latest-handshakes 2>/dev/null | awk '{print $2}' | head -1)
    if [ -n "$hs" ] && [ "$hs" -gt 0 ]; then
        echo "  Last handshake: $(( $(date +%s) - hs ))s ago"
    else
        log_warn "No WireGuard handshake on $iface yet"
    fi
    local ip
    ip=$(_vpn_exit_ip "$iface")
    if [ -n "$ip" ]; then
        log_success "Exit IP through $name: $ip"
    else
        log_error "No connectivity through $iface"
        return 1
    fi
}

#───────────────────────────────────────────────────────────────────────
# paqctl access / reload
#───────────────────────────────────────────────────────────────────────

access_command() {
    local sub="${1:-show}"
    [ $# -gt 0 ] && shift
    case "$sub" in
        show)  _access_require_server || return 1; "$INSTALL_DIR/bin/paqet" check -c "$INSTALL_DIR/config.yaml" ;;
        test)
            _access_require_server || return 1
            [ $# -ge 3 ] || { log_error "Usage: paqctl access test USER tcp|udp HOST:PORT"; return 2; }
            "$INSTALL_DIR/bin/paqet" check -q -c "$INSTALL_DIR/config.yaml" -r "$1 $2 $3" ;;
        edit)  access_edit ;;
        *) log_error "Unknown: paqctl access $sub"; echo "  Usage: paqctl access [show | edit | test USER tcp|udp HOST:PORT]" >&2; return 2 ;;
    esac
}

access_edit() {
    _access_require_server || return 1
    if ! _has_tty; then
        log_error "access edit needs a terminal. Edit $ACCESS_ROUTING_FILE and run: sudo paqctl reload"
        return 1
    fi
    local editor="${VISUAL:-${EDITOR:-}}" e
    if [ -z "$editor" ]; then
        for e in nano vim vi; do command -v "$e" &>/dev/null && { editor="$e"; break; }; done
    fi
    [ -n "$editor" ] || { log_error "No editor found. Set EDITOR"; return 1; }
    local backup
    backup=$(_access_backup) || return 1
    _access_routing_template
    while true; do
        # shellcheck disable=SC2086
        $editor "$ACCESS_ROUTING_FILE" < /dev/tty > /dev/tty
        if cmp -s "$ACCESS_ROUTING_FILE" "$backup/routing.yaml" 2>/dev/null; then
            log_info "No changes made"
            _access_done "$backup"
            return 0
        fi
        _access_sync_config
        if _access_validate; then
            break
        fi
        if ! _confirm "Edit again? (no: discard your changes)"; then
            _access_restore "$backup"
            _access_done "$backup"
            log_info "Changes discarded"
            return 1
        fi
    done
    if ! _access_apply "$backup"; then _access_done "$backup"; return 1; fi
    _access_done "$backup"
}

access_reload() {
    _access_require_server || return 1
    _access_commit -
}
