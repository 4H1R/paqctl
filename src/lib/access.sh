#═══════════════════════════════════════════════════════════════════════
# Multi-user access (paqet server)
#
# users.yaml   managed by paqctl ('paqctl user', 'paqctl vpn'): one flow
#              mapping per line, so it can be edited without a YAML parser.
# routing.yaml hand-edited outbounds and rules ('paqctl access edit').
#
# Both are passed to paqet as access_file. paqet tells users apart by key;
# transport.kcp.key keeps working as the user "default" (outbound direct).
#═══════════════════════════════════════════════════════════════════════

ACCESS_USERS_FILE="${INSTALL_DIR}/users.yaml"
ACCESS_ROUTING_FILE="${INSTALL_DIR}/routing.yaml"

_access_valid_name() { [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$ ]]; }
# Keys go into double-quoted YAML: no quotes, backslashes or control chars
_access_valid_key() { [[ "$1" =~ ^[A-Za-z0-9+/=_.:@-]{8,128}$ ]]; }
# WireGuard interface names: kernel limit 15 bytes
_access_valid_iface() { [[ "$1" =~ ^[a-z][a-z0-9-]{0,14}$ ]]; }

# _access_users -> "name<TAB>key<TAB>outbound" per user
_access_users() {
    [ -f "$ACCESS_USERS_FILE" ] || return 0
    sed -n 's/^  - {name: "\([^"]*\)", key: "\([^"]*\)", outbound: "\([^"]*\)"}[[:space:]]*$/\1\t\2\t\3/p' "$ACCESS_USERS_FILE"
}

# _access_vpns -> "name<TAB>interface<TAB>dns" per managed VPN outbound
_access_vpns() {
    [ -f "$ACCESS_USERS_FILE" ] || return 0
    sed -n 's/^  - {name: "\([^"]*\)", type: "direct", interface: "\([^"]*\)"\(, dns: "\([^"]*\)"\)\{0,1\}}[[:space:]]*$/\1\t\2\t\4/p' "$ACCESS_USERS_FILE"
}

# _access_binary_ok BIN: false if users are configured and BIN cannot serve
# them (a build without multi-user support ignores access_file)
_access_binary_ok() {
    grep -q '^access_file:' "$INSTALL_DIR/config.yaml" 2>/dev/null || return 0
    "$1" check --help &>/dev/null
}

_access_user_count() { _access_users | grep -c . || true; }

# _access_write_users USERS VPNS: rewrite users.yaml from TSV lists
_access_write_users() {
    local users="$1" vpns="$2" tmp n k o i d
    tmp=$(mktemp "${ACCESS_USERS_FILE}.XXXXXX") || return 1
    chmod 600 "$tmp"
    {
        echo "# Managed by paqctl: change with 'paqctl user ...' and 'paqctl vpn ...'."
        echo "# Write your own outbounds and rules in routing.yaml ('paqctl access edit')."
        if [ -n "$users" ]; then
            echo "users:"
            while IFS=$'\t' read -r n k o; do
                [ -n "$n" ] && printf '  - {name: "%s", key: "%s", outbound: "%s"}\n' "$n" "$k" "$o"
            done <<< "$users"
        else
            echo "users: []"
        fi
        if [ -n "$vpns" ]; then
            echo "outbounds:"
            while IFS=$'\t' read -r n i d; do
                [ -n "$n" ] || continue
                if [ -n "$d" ]; then
                    printf '  - {name: "%s", type: "direct", interface: "%s", dns: "%s"}\n' "$n" "$i" "$d"
                else
                    printf '  - {name: "%s", type: "direct", interface: "%s"}\n' "$n" "$i"
                fi
            done <<< "$vpns"
        else
            echo "outbounds: []"
        fi
    } > "$tmp"
    mv -f "$tmp" "$ACCESS_USERS_FILE"
}

# The access_file line for config.yaml, or nothing when no file exists
_access_file_yaml() {
    [ "${ROLE:-}" = "server" ] && [ "${BACKEND:-paqet}" = "paqet" ] || return 0
    local list="" f
    for f in "$ACCESS_USERS_FILE" "$ACCESS_ROUTING_FILE"; do
        [ -f "$f" ] || continue
        list="${list:+$list, }\"$f\""
    done
    [ -n "$list" ] || return 0
    echo "access_file: [$list]"
}

# Put the current access_file line into an existing config.yaml (or remove
# it), leaving everything else as it is
_access_sync_config() {
    local cfg="${1:-$INSTALL_DIR/config.yaml}" line tmp
    [ -f "$cfg" ] || return 1
    line=$(_access_file_yaml)
    tmp=$(mktemp "${cfg}.XXXXXX") || return 1
    chmod 600 "$tmp"
    grep -v '^access_file:' "$cfg" > "$tmp" || true
    if [ -n "$line" ]; then
        # keep exactly one blank line before it
        sed -i -e :a -e '/^\n*$/{$d;N;ba' -e '}' "$tmp"
        printf '\n%s\n' "$line" >> "$tmp"
    fi
    mv -f "$tmp" "$cfg"
}

# Egress allow entries ("tcp|udp IP PORT|*") for what outbounds reach
# themselves: SOCKS5/HTTP proxies and VPN DNS servers, usually on loopback or
# private addresses the egress guard would otherwise block.
_access_egress_targets() {
    [ "${ROLE:-}" = "server" ] && [ "${BACKEND:-paqet}" = "paqet" ] || return 0
    grep -q '^access_file:' "$INSTALL_DIR/config.yaml" 2>/dev/null || return 0
    "$INSTALL_DIR/bin/paqet" check -q --egress -c "$INSTALL_DIR/config.yaml" 2>/dev/null || true
}
