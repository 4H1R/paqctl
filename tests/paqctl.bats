#!/usr/bin/env bats
# Tests for the paqctl management CLI (the script embedded in paqctl.sh).
# They need no root and touch nothing outside a temp directory.

setup() {
    ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    WORK="$(mktemp -d)"
    mkdir -p "$WORK/opt"
    "$ROOT/tests/extract-management.sh" "$ROOT/paqctl.sh" "$WORK/opt" > "$WORK/paqctl"
    chmod +x "$WORK/paqctl"
    P="$WORK/paqctl"
}

teardown() {
    rm -rf "$WORK"
}

# Source the script's functions without running a command
load_paqctl() {
    export PAQCTL_SOURCE_ONLY=1
    # shellcheck disable=SC1090
    source "$P"
}

@test "installer and management script pass bash -n" {
    bash -n "$ROOT/paqctl.sh"
    bash -n "$P"
}

@test "paqctl.sh is up to date with src/" {
    run bash "$ROOT/build.sh" --check
    echo "$output"
    [ "$status" -eq 0 ]
}

@test "no function is defined in more than one source file" {
    # Shared code lives in src/lib and is included into both scripts by build.sh
    # (definitions inside heredocs belong to generated helper scripts and are skipped)
    run bash -c '
        cd "$1/src"
        for f in lib/*.sh installer/*.sh management/*.sh; do
            awk -v f="$f" "
                hd != \"\" { if (\$0 == hd) hd = \"\"; next }
                /^[A-Za-z_][A-Za-z0-9_]*\\(\\) *\\{/ { n = \$0; sub(/\\(.*/, \"\", n); print n, f }
                match(\$0, /<<-? *[\x27\"]?[A-Za-z_][A-Za-z0-9_]*[\x27\"]? *\$/) && \$0 !~ /<<</ {
                    hd = substr(\$0, RSTART); gsub(/[<\x27\" -]/, \"\", hd)
                }" "$f"
        done | sort | awk "{ if (\$1 == prev && \$2 != prevf) print \"duplicate: \" \$1 \" in \" prevf \" and \" \$2; prev = \$1; prevf = \$2 }"' _ "$ROOT"
    echo "$output"
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

@test "help lists every registered command" {
    run "$P" help
    [ "$status" -eq 0 ]
    local names
    names=$(PAQCTL_SOURCE_ONLY=1 bash -c "source '$P'; _command_names")
    [ -n "$names" ]
    while IFS= read -r name; do
        if [[ "$output" != *"  $name "* ]]; then
            echo "help is missing: $name"
            return 1
        fi
    done <<< "$names"
}

@test "every registered command has a handler in _main" {
    run env PAQCTL_SOURCE_ONLY=1 bash -c '
        source "$1"
        body=$(declare -f _main)
        for n in $(_command_names); do
            grep -qE "^ +${n}\)" <<< "$body" || { echo "no handler: $n"; exit 1; }
        done' _ "$P"
    echo "$output"
    [ "$status" -eq 0 ]
}

@test "aliases resolve to their canonical command" {
    load_paqctl
    [ "$(_resolve_command rotate)" = "rotate-key" ]
    [ "$(_resolve_command top)" = "monitor" ]
    [ "$(_resolve_command clean)" = "cleanup" ]
    [ "$(_resolve_command share)" = "export" ]
    [ "$(_resolve_command dns)" = "routing" ]
    [ "$(_resolve_command -h)" = "help" ]
    run _resolve_command nope
    [ "$status" -ne 0 ]
}

@test "unknown command suggests the closest one and exits 2" {
    run "$P" staus
    [ "$status" -eq 2 ]
    [[ "$output" == *"Unknown command: staus"* ]]
    [[ "$output" == *"paqctl status"* ]]

    run "$P" rotat
    [ "$status" -eq 2 ]
    [[ "$output" == *"paqctl rotate-key"* ]]

    run "$P" qqqqqq
    [ "$status" -eq 2 ]
    [[ "$output" != *"Did you mean"* ]]
}

@test "help <command> shows usage, aliases and details" {
    run "$P" help top
    [ "$status" -eq 0 ]
    [[ "$output" == *"paqctl monitor"* ]]
    [[ "$output" == *"Aliases: top clients"* ]]

    run "$P" help config
    [ "$status" -eq 0 ]
    [[ "$output" == *"config set KEY=VALUE"* ]]

    run "$P" help nonsense
    [ "$status" -eq 2 ]
}

@test "help, version and completion work without root" {
    run "$P" help
    [ "$status" -eq 0 ]
    run "$P" version
    [ "$status" -eq 0 ]
    [[ "$output" == *"paqctl version"* ]]
    run "$P" completion bash
    [ "$status" -eq 0 ]
}

@test "state-changing commands refuse to run without root" {
    [ "$(id -u)" -ne 0 ] || skip "running as root"
    run "$P" status
    [ "$status" -eq 1 ]
    [[ "$output" == *"must be run as root"* ]]
}

@test "bash completion script is valid and completes commands" {
    run "$P" completion bash
    [ "$status" -eq 0 ]
    bash -n <<< "$output"
    [[ "$output" == *"rotate-key"* ]]

    run bash -c '
        source <("$1" completion bash)
        COMP_WORDS=(paqctl sta); COMP_CWORD=1; _paqctl; echo "${COMPREPLY[*]}"
        COMP_WORDS=(paqctl watchdog ""); COMP_CWORD=2; _paqctl; echo "${COMPREPLY[*]}"
        COMP_WORDS=(paqctl -y logs --backend ""); COMP_CWORD=4; _paqctl; echo "${COMPREPLY[*]}"' _ "$P"
    [ "$status" -eq 0 ]
    [[ "${lines[0]}" == *status* ]]
    [[ "${lines[0]}" == *start* ]]
    [ "${lines[1]}" = "enable disable status" ]
    [ "${lines[2]}" = "paqet gfk" ]
}

@test "zsh completion wraps the bash one" {
    run "$P" completion zsh
    [ "$status" -eq 0 ]
    [[ "${lines[0]}" == "#compdef paqctl" ]]
    run "$P" completion fish
    [ "$status" -eq 2 ]
}

@test "output has no colour codes when not a terminal" {
    run "$P" help
    [ "$status" -eq 0 ]
    [[ "$output" != *$'\033['* ]]
}

@test "global flags are accepted anywhere and removed from arguments" {
    run "$P" --no-color help -y status
    [ "$status" -eq 0 ]
    [[ "$output" == *"paqctl status"* ]]
}

@test "ban targets are validated (IPv4, IPv6, CIDR)" {
    load_paqctl
    [ "$(_parse_ban_target 203.0.113.7)" = "4 203.0.113.7" ]
    [ "$(_parse_ban_target 198.51.100.0/24)" = "4 198.51.100.0/24" ]
    [ "$(_parse_ban_target 2001:db8::1)" = "6 2001:db8::1" ]
    [ "$(_parse_ban_target 2001:db8::/32)" = "6 2001:db8::/32" ]
    [ "$(_parse_ban_target ::1)" = "6 ::1" ]
    for bad in 999.1.1.1 1.2.3 1.2.3.4/33 1.2.3.4/x 2001:db8::/129 2001:::1 1::2::3 \
               12345::1 abc "" "1.2.3.4; rm -rf /" "1.2.3.4 5.6.7.8"; do
        if _parse_ban_target "$bad" >/dev/null; then
            echo "accepted invalid target: '$bad'"
            return 1
        fi
    done
}

@test "JSON helpers escape correctly" {
    load_paqctl
    [ "$(_json_str 'a"b\c')" = '"a\"b\\c"' ]
    [ "$(_json_str $'line1\nline2')" = '"line1\nline2"' ]
    [ "$(_json_bool true)" = "true" ]
    [ "$(_json_bool nope)" = "false" ]
    [ "$(_json_num 42)" = "42" ]
    [ "$(_json_num abc)" = "null" ]
}

@test "export URI encodes the paqet client fields" {
    load_paqctl
    BACKEND=paqet ROLE=server LISTEN_PORT=8443 ENCRYPTION_KEY=0123456789abcdef \
        SOCKS_PORT=1080 ROUTING_MODE=socks5 KCP_PROFILE=standard KCP_MTU=1300
    uri=$(_build_export_uri 203.0.113.5)
    [[ "$uri" == paqet://* ]]
    decoded=$(printf '%s' "${uri#paqet://}" | base64 -d)
    [ "$decoded" = "paqet|203.0.113.5|8443|0123456789abcdef|1080|socks5|14000|127.0.0.1:80|standard|1300" ]

    # host:port form keeps the explicit port
    uri=$(_build_export_uri 203.0.113.5:9443)
    decoded=$(printf '%s' "${uri#paqet://}" | base64 -d)
    [[ "$decoded" == "paqet|203.0.113.5|9443|"* ]]

    # a non-default cipher is carried as an 11th field
    KCP_BLOCK=aes-128-gcm
    uri=$(_build_export_uri 203.0.113.5)
    decoded=$(printf '%s' "${uri#paqet://}" | base64 -d)
    [ "$decoded" = "paqet|203.0.113.5|8443|0123456789abcdef|1080|socks5|14000|127.0.0.1:80|standard|1300|aes-128-gcm" ]
}

@test "import takes the cipher from the string, and keeps the local one for older strings" {
    load_paqctl
    INSTALL_DIR="$WORK/opt"
    ROLE=client BACKEND=paqet INTERFACE=eth0 LOCAL_IP=192.0.2.10 GATEWAY_MAC=aa:bb:cc:dd:ee:ff
    backup_config() { return 1; }
    is_running() { return 1; }
    start_paqet() { return 0; }
    s=$(printf '%s' "paqet|203.0.113.5|8443|0123456789abcdef|1080|socks5|14000|127.0.0.1:80|standard|1300|aes-128-gcm" | base64 | tr -d '\n')
    import_config_string "paqet://$s"
    [ "$KCP_BLOCK" = "aes-128-gcm" ]
    grep -qx '    block: "aes-128-gcm"' "$WORK/opt/config.yaml"
    grep -qx '    key: "0123456789abcdef"' "$WORK/opt/config.yaml"
    # an old 10-field string keeps the cipher already configured
    s=$(printf '%s' "paqet|203.0.113.6|8443|fedcba9876543210|1080|socks5|14000|127.0.0.1:80|standard|1300" | base64 | tr -d '\n')
    import_config_string "paqet://$s"
    grep -qx '    block: "aes-128-gcm"' "$WORK/opt/config.yaml"
    grep -q '203.0.113.6:8443' "$WORK/opt/config.yaml"
    # a bad cipher is refused
    s=$(printf '%s' "paqet|203.0.113.5|8443|0123456789abcdef|1080|socks5|14000|127.0.0.1:80|standard|1300|rot13" | base64 | tr -d '\n')
    run import_config_string "paqet://$s"
    [ "$status" -eq 1 ]
}

@test "export URI encodes the GFK client fields" {
    load_paqctl
    BACKEND=gfw-knocker GFK_AUTH_CODE=abcd1234 GFK_PORT_MAPPINGS=14000:443 GFK_SOCKS_VIO_PORT=14000
    uri=$(_build_export_uri 203.0.113.5)
    decoded=$(printf '%s' "${uri#gfk://}" | base64 -d)
    [ "$decoded" = "gfk|203.0.113.5|abcd1234|14000:443|14000" ]
}

@test "config set validates keys and values" {
    load_paqctl
    _config_validate LISTEN_PORT 9443
    _config_validate KCP_MTU 1200
    _config_validate REMOTE_SERVER 203.0.113.5:8443
    _config_validate REMOTE_SERVER "[2001:db8::1]:8443"
    _config_validate ROUTING_MODE forward
    _config_validate ENCRYPTION_KEY 0123456789abcdef0123456789abcdef
    run _config_validate LISTEN_PORT 70000;      [ "$status" -eq 1 ]
    run _config_validate KCP_MTU 100;            [ "$status" -eq 1 ]
    run _config_validate ROUTING_MODE magic;     [ "$status" -eq 1 ]
    run _config_validate ENCRYPTION_KEY 'a"b';   [ "$status" -eq 1 ]
    run _config_validate REMOTE_SERVER host;     [ "$status" -eq 1 ]
    run _config_validate BACKEND paqet;          [ "$status" -eq 3 ]
}

@test "YAML escaping never adds quotes and escapes \\ and \"" {
    load_paqctl
    [ "$(_escape_yaml 'plain')" = 'plain' ]
    [ "$(_escape_yaml 'a:b #c')" = 'a:b #c' ]
    [ "$(_escape_yaml 'say "hi"')" = 'say \"hi\"' ]
    [ "$(_escape_yaml 'back\slash')" = 'back\\slash' ]
    [ "$(_escape_yaml ' lead')" = ' lead' ]
}

@test "config.yaml keeps the existing KCP mode and only writes manual params in manual mode" {
    load_paqctl
    INSTALL_DIR="$WORK/opt"
    ROLE=server LISTEN_PORT=8443 INTERFACE=eth0 LOCAL_IP=203.0.113.5 GATEWAY_MAC=aa:bb:cc:dd:ee:ff
    ENCRYPTION_KEY=0123456789abcdef KCP_SOCKBUF=4194304 KCP_CONN=8
    unset KCP_MODE

    # no config yet -> default "fast"
    generate_paqet_yaml "$WORK/opt/config.yaml"
    grep -q '^    mode: "fast"$' "$WORK/opt/config.yaml"
    ! grep -q 'nodelay:' "$WORK/opt/config.yaml"
    # sockbuf belongs to network.pcap, never to transport.kcp; conn is not a server key
    awk '/^  pcap:/{p=1;next} p&&/^    sockbuf:/{found=1} /^[^ ]/{p=0} END{exit !found}' "$WORK/opt/config.yaml"
    ! awk '/^  kcp:/{k=1;next} k&&/^    (sockbuf|conn):/{bad=1} END{exit !bad}' "$WORK/opt/config.yaml"

    # an existing fast2 config stays fast2 when regenerated
    sed -i 's/mode: "fast"/mode: "fast2"/' "$WORK/opt/config.yaml"
    generate_paqet_yaml "$WORK/opt/new.yaml"
    grep -q '^    mode: "fast2"$' "$WORK/opt/new.yaml"

    # an explicit KCP_MODE wins; manual writes the tuning knobs
    KCP_MODE=manual KCP_NODELAY=1 KCP_INTERVAL=10 KCP_RESEND=2 KCP_NOCONGESTION=1
    generate_paqet_yaml "$WORK/opt/manual.yaml"
    grep -q '^    mode: "manual"$' "$WORK/opt/manual.yaml"
    grep -q '^    nodelay: 1$' "$WORK/opt/manual.yaml"
    grep -q '^    interval: 10$' "$WORK/opt/manual.yaml"

    # garbage mode falls back to fast
    KCP_MODE=turbo generate_paqet_yaml "$WORK/opt/bad.yaml"
    grep -q '^    mode: "fast"$' "$WORK/opt/bad.yaml"
}

@test "config set accepts the KCP modes paqet supports" {
    load_paqctl
    for m in normal fast fast2 fast3 manual; do _config_validate KCP_MODE "$m"; done
    run _config_validate KCP_MODE turbo
    [ "$status" -eq 1 ]
}

@test "regeneration preserves the existing AES-GCM cipher through a settings save/load" {
    load_paqctl
    INSTALL_DIR="$WORK/opt"
    ROLE=server ENCRYPTION_KEY=0123456789abcdef
    unset KCP_BLOCK
    printf 'transport:\n  kcp:\n    mode: "fast2"\n    block: "aes-128-gcm"\n' > "$INSTALL_DIR/config.yaml"
    save_settings
    _load_settings
    generate_paqet_yaml "$INSTALL_DIR/config.yaml"
    grep -qx '    block: "aes-128-gcm"' "$INSTALL_DIR/config.yaml"
    grep -qx '    mode: "fast2"' "$INSTALL_DIR/config.yaml"
    # The same upgrade must preserve encryption on a paqctl client.
    ROLE=client REMOTE_SERVER=203.0.113.5:8443
    generate_paqet_yaml "$INSTALL_DIR/config.yaml"
    grep -qx '    block: "aes-128-gcm"' "$INSTALL_DIR/config.yaml"
    # An unrecognized hand-edited cipher must fail without overwriting config.
    sed -i 's/aes-128-gcm/unknown-cipher/' "$INSTALL_DIR/config.yaml"
    cp "$INSTALL_DIR/config.yaml" "$WORK/before.yaml"
    run generate_paqet_yaml "$INSTALL_DIR/config.yaml"
    [ "$status" -eq 1 ]
    cmp "$WORK/before.yaml" "$INSTALL_DIR/config.yaml"
}

@test "cipher buffers and log level survive save/load and generate for both roles" {
    load_paqctl
    INSTALL_DIR="$WORK/opt"
    ROLE=server ENCRYPTION_KEY=0123456789abcdef
    KCP_BLOCK=aes-128-gcm KCP_MODE=fast2 LOG_LEVEL=warn
    KCP_SNDWND=2048 KCP_RCVWND=2048 KCP_SOCKBUF=16777216
    KCP_SMUXBUF=8388608 KCP_STREAMBUF=4194304
    save_settings
    unset KCP_BLOCK KCP_MODE LOG_LEVEL KCP_SNDWND KCP_RCVWND KCP_SOCKBUF KCP_SMUXBUF KCP_STREAMBUF
    _load_settings
    for ROLE in server client; do
        generate_paqet_yaml "$WORK/$ROLE.yaml"
        grep -qx '    block: "aes-128-gcm"' "$WORK/$ROLE.yaml"
        grep -qx '    mode: "fast2"' "$WORK/$ROLE.yaml"
        grep -qx '  level: "warn"' "$WORK/$ROLE.yaml"
        grep -qx '    sndwnd: 2048' "$WORK/$ROLE.yaml"
        grep -qx '    rcvwnd: 2048' "$WORK/$ROLE.yaml"
        grep -qx '    sockbuf: 16777216' "$WORK/$ROLE.yaml"
        grep -qx '    smuxbuf: 8388608' "$WORK/$ROLE.yaml"
        grep -qx '    streambuf: 4194304' "$WORK/$ROLE.yaml"
    done
}

@test "new installs retain the default cipher and buffer sizes" {
    load_paqctl
    INSTALL_DIR="$WORK/opt"
    ROLE=server
    unset KCP_BLOCK KCP_STREAMBUF LOG_LEVEL
    generate_paqet_yaml "$WORK/default.yaml"
    grep -qx '    block: "aes"' "$WORK/default.yaml"
    grep -qx '    streambuf: 8388608' "$WORK/default.yaml"
    grep -qx '  level: "info"' "$WORK/default.yaml"
}

@test "config set validates cipher buffer sizes log levels and paqet window limits" {
    load_paqctl
    _config_validate KCP_BLOCK aes-128-gcm
    _config_validate KCP_BLOCK aes
    run _config_validate KCP_BLOCK garbage; [ "$status" -eq 1 ]
    for key in KCP_SOCKBUF KCP_SMUXBUF KCP_STREAMBUF; do
        _config_validate "$key" 1024
        _config_validate "$key" 16777216
        for bad in 0 1023 -1 1MB 2147483648; do
            run _config_validate "$key" "$bad"; [ "$status" -eq 1 ]
        done
    done
    for level in debug info warn error fatal none; do _config_validate LOG_LEVEL "$level"; done
    run _config_validate LOG_LEVEL verbose; [ "$status" -eq 1 ]
    for key in KCP_SNDWND KCP_RCVWND; do
        _config_validate "$key" 1
        _config_validate "$key" 2048
        _config_validate "$key" 32768
        run _config_validate "$key" 32769; [ "$status" -eq 1 ]
        run _config_validate "$key" 0; [ "$status" -eq 1 ]
    done
}

@test "secrets are masked" {
    load_paqctl
    [ "$(_mask_secret 0123456789abcdef)" = "0123****ef" ]
    [ "$(_mask_secret short)" = "****" ]
}

@test "levenshtein distance" {
    load_paqctl
    [ "$(_levenshtein status staus)" = "1" ]
    [ "$(_levenshtein kitten sitting)" = "3" ]
    [ "$(_levenshtein same same)" = "0" ]
}

@test "egress allow-list entries are parsed and validated" {
    load_paqctl
    [ "$(_egress_parse_allow 127.0.0.1)" = "4|127.0.0.1|" ]
    [ "$(_egress_parse_allow 127.0.0.1:80)" = "4|127.0.0.1|80" ]
    [ "$(_egress_parse_allow 10.0.0.0/8)" = "4|10.0.0.0/8|" ]
    [ "$(_egress_parse_allow 10.1.0.0/16:5432)" = "4|10.1.0.0/16|5432" ]
    [ "$(_egress_parse_allow fd00::5)" = "6|fd00::5|" ]
    [ "$(_egress_parse_allow fd00::/8)" = "6|fd00::/8|" ]
    [ "$(_egress_parse_allow '[fd00::5]:443')" = "6|fd00::5|443" ]
    [ "$(_egress_parse_allow '[fd00::/64]:443')" = "6|fd00::/64|443" ]
    for bad in "" 256.0.0.1 10.0.0.0/33 127.0.0.1:0 127.0.0.1:70000 fd00::/129 '[fd00::5]' \
               'fd00::1::2' example.com '127.0.0.1;reboot' '$(id)' 1.2.3.4/x; do
        if _egress_parse_allow "$bad" >/dev/null; then echo "accepted: $bad"; return 1; fi
    done
    _egress_valid_allow ""
    _egress_valid_allow "127.0.0.1:80, 10.0.0.0/8 [fd00::5]:443"
    ! _egress_valid_allow "127.0.0.1:80, nope"
    _config_validate EGRESS_ALLOW "127.0.0.1:80,10.0.0.0/8"
    _config_validate EGRESS_ALLOW ""
    ! _config_validate EGRESS_ALLOW "127.0.0.1:80 \$(id)"
    _config_validate EGRESS_GUARD true
    _config_validate EGRESS_GUARD false
    ! _config_validate EGRESS_GUARD yes
}

@test "egress guard is only wanted on a paqet server that has not switched it off" {
    load_paqctl
    BACKEND=paqet ROLE=server; unset EGRESS_GUARD
    _egress_guard_wanted
    EGRESS_GUARD=false; ! _egress_guard_wanted
    EGRESS_GUARD=true ROLE=client; ! _egress_guard_wanted
    ROLE=server BACKEND=gfw-knocker; ! _egress_guard_wanted
}

@test "egress settings survive save/load; invalid values are ignored on load" {
    load_paqctl
    INSTALL_DIR="$WORK/opt"
    ROLE=server EGRESS_GUARD=false EGRESS_ALLOW="127.0.0.1:80, 10.0.0.0/8"
    save_settings
    grep -qx 'EGRESS_GUARD="false"' "$WORK/opt/settings.conf"
    grep -qx 'EGRESS_ALLOW="127.0.0.1:80, 10.0.0.0/8"' "$WORK/opt/settings.conf"
    unset EGRESS_GUARD EGRESS_ALLOW
    _load_settings
    [ "$EGRESS_GUARD" = false ]
    [ "$EGRESS_ALLOW" = "127.0.0.1:80, 10.0.0.0/8" ]

    unset EGRESS_GUARD EGRESS_ALLOW
    save_settings
    grep -qx 'EGRESS_GUARD="true"' "$WORK/opt/settings.conf"

    sed -i 's/^EGRESS_ALLOW=.*/EGRESS_ALLOW="127.0.0.1:80 nope"/; s/^EGRESS_GUARD=.*/EGRESS_GUARD="maybe"/' "$WORK/opt/settings.conf"
    unset EGRESS_GUARD EGRESS_ALLOW
    _load_settings
    [ -z "${EGRESS_GUARD:-}" ]
    [ -z "${EGRESS_ALLOW:-}" ]
}

@test "egress guard rules: published ports and DNS first, allow-list before deny, all ranges denied" {
    load_paqctl
    printf 'nameserver 127.0.0.53\nnameserver fe80::1%%eth0\noptions edns0\n' > "$WORK/resolv.conf"
    _EGRESS_RESOLV_CONF="$WORK/resolv.conf"
    EGRESS_ALLOW="127.0.0.1:80, 10.0.0.0/8, [fd00::5]:443"
    iptables()  { echo "$*" >> "$WORK/v4"; }
    ip6tables() { echo "$*" >> "$WORK/v6"; }
    _egress_build_family iptables
    _egress_build_family ip6tables

    # IPv4 chain, in order
    chain4=$(grep -- "-A PAQCTL_EGRESS " "$WORK/v4" | sed 's/^-w -A PAQCTL_EGRESS //')
    [ "$(sed -n 1p <<< "$chain4")" = "-m conntrack --ctstate DNAT -j RETURN" ]
    [ "$(sed -n 2p <<< "$chain4")" = "-d 127.0.0.53 -p udp --dport 53 -j RETURN" ]
    [ "$(sed -n 3p <<< "$chain4")" = "-d 127.0.0.53 -p tcp --dport 53 -j RETURN" ]
    [ "$(sed -n 4p <<< "$chain4")" = "-d 127.0.0.1 -p tcp --dport 80 -j RETURN" ]
    [ "$(sed -n 5p <<< "$chain4")" = "-d 127.0.0.1 -p udp --dport 80 -j RETURN" ]
    [ "$(sed -n 6p <<< "$chain4")" = "-d 10.0.0.0/8 -j RETURN" ]
    for r in $_EGRESS_BLOCK4; do
        grep -qx -- "-d $r -j PAQCTL_EGRESS_DENY" <<< "$chain4" || { echo "not denied: $r"; return 1; }
    done
    [ "$(tail -1 <<< "$chain4")" = "-d 240.0.0.0/4 -j PAQCTL_EGRESS_DENY" ]
    ! grep -q fd00 "$WORK/v4"
    grep -q -- "-A PAQCTL_EGRESS_DENY -p tcp -j REJECT --reject-with tcp-reset" "$WORK/v4"
    grep -q -- "-A PAQCTL_EGRESS_DENY -j REJECT --reject-with icmp-admin-prohibited" "$WORK/v4"

    # IPv6: zone stripped from the resolver, only v6 allow entries
    chain6=$(grep -- "-A PAQCTL_EGRESS " "$WORK/v6" | sed 's/^-w -A PAQCTL_EGRESS //')
    grep -qx -- "-d fe80::1 -p udp --dport 53 -j RETURN" <<< "$chain6"
    grep -qx -- "-d fd00::5 -p tcp --dport 443 -j RETURN" <<< "$chain6"
    ! grep -q -e 127.0.0 -e 10.0.0.0 <<< "$chain6"
    for r in $_EGRESS_BLOCK6; do
        grep -qx -- "-d $r -j PAQCTL_EGRESS_DENY" <<< "$chain6" || { echo "not denied: $r"; return 1; }
    done
    grep -q -- "--reject-with icmp6-adm-prohibited" "$WORK/v6"
}

@test "egress guard falls back to localhost DNS when resolv.conf has no nameserver" {
    load_paqctl
    : > "$WORK/resolv.conf"
    _EGRESS_RESOLV_CONF="$WORK/resolv.conf"
    [ "$(_egress_resolvers 4)" = "127.0.0.1" ]
    [ "$(_egress_resolvers 6)" = "::1" ]
    _EGRESS_RESOLV_CONF="$WORK/missing"
    [ "$(_egress_resolvers 4)" = "127.0.0.1" ]
}

@test "saved firewall rules never contain the egress guard" {
    load_paqctl
    : > "$WORK/calls"
    _egress_guard_active()  { true; }
    _egress_guard_remove()  { echo remove >> "$WORK/calls"; }
    _persist_iptables_rules_now() { echo save >> "$WORK/calls"; }
    _egress_guard_apply()   { echo apply >> "$WORK/calls"; }
    persist_iptables_rules
    [ "$(tr '\n' ' ' < "$WORK/calls")" = "remove save apply " ]

    : > "$WORK/calls"
    _egress_guard_active()  { false; }
    persist_iptables_rules
    [ "$(tr '\n' ' ' < "$WORK/calls")" = "save " ]
}

@test "blocked connections are summarised from the kernel log" {
    load_paqctl
    journalctl() {
        cat << 'LOG'
paqctl-egress: IN= OUT=eth0 SRC=203.0.113.5 DST=169.254.169.254 LEN=60 TOS=0x00 PREC=0x00 TTL=64 ID=1 DF PROTO=TCP SPT=40000 DPT=80 WINDOW=64240 RES=0x00 SYN URGP=0
paqctl-egress: IN= OUT=eth0 SRC=203.0.113.5 DST=169.254.169.254 LEN=60 TOS=0x00 PREC=0x00 TTL=64 ID=2 DF PROTO=TCP SPT=40001 DPT=80 WINDOW=64240 RES=0x00 SYN URGP=0
paqctl-egress: IN= OUT=docker0 SRC=172.17.0.1 DST=172.17.0.2 LEN=40 TOS=0x00 PREC=0x00 TTL=64 ID=3 PROTO=UDP SPT=5000 DPT=6379 LEN=20
unrelated kernel line DST=1.1.1.1 PROTO=TCP DPT=1
LOG
    }
    out=$(_egress_recent_blocks)
    [ "$(sed -n 1p <<< "$out" | xargs)" = "2 169.254.169.254:80 (TCP)" ]
    [ "$(sed -n 2p <<< "$out" | xargs)" = "1 172.17.0.2:6379 (UDP)" ]
    [ "$(wc -l <<< "$out")" -eq 2 ]
}

@test "forward mode warns when the target is on the server's private side" {
    load_paqctl
    [[ "$(_egress_forward_hint 127.0.0.1:80)" == *'EGRESS_ALLOW="127.0.0.1:80"'* ]]
    [[ "$(_egress_forward_hint localhost:2053)" == *'EGRESS_ALLOW="127.0.0.1:2053"'* ]]
    [[ "$(_egress_forward_hint 172.20.0.5:5432)" == *'EGRESS_ALLOW="172.20.0.5:5432"'* ]]
    [[ "$(_egress_forward_hint '[::1]:8080')" == *'EGRESS_ALLOW="[::1]:8080"'* ]]
    [ -z "$(_egress_forward_hint 203.0.113.5:443)" ]
    [ -z "$(_egress_forward_hint example.com:443)" ]
    [ -z "$(_egress_forward_hint 172.32.0.1:80)" ]
}

# ---- multi-user: users.yaml, routing.yaml, VPN configs ----

# A stand-in paqet binary: 'secret' prints a fixed key, 'check' validates by
# looking for a marker and prints egress targets.
fake_paqet() {
    mkdir -p "$WORK/opt/bin"
    cat > "$WORK/opt/bin/paqet" << 'FAKE'
#!/bin/bash
case "$1" in
    secret) echo "f00dfeedf00dfeedf00dfeedf00dfeed" ;;
    check)
        [ "${2:-}" = "--help" ] && exit 0
        cfg=""; prev=""
        for a in "$@"; do [ "$prev" = "-c" ] && cfg="$a"; prev="$a"; done
        files=$(sed -n 's/^access_file: \[\(.*\)\]$/\1/p' "$cfg" | tr -d '"' | tr ',' ' ')
        for f in $files; do grep -q INVALID "$f" && { echo "validation failed: bad outbound" >&2; exit 1; }; done
        case " $* " in *" --egress "*) echo "tcp 127.0.0.1 10808"; echo "udp 127.0.0.1 *"; echo "udp 10.2.0.1 53" ;; esac
        exit 0 ;;
esac
FAKE
    chmod +x "$WORK/opt/bin/paqet"
}

server_env() {
    load_paqctl
    INSTALL_DIR="$WORK/opt"
    ACCESS_USERS_FILE="$WORK/opt/users.yaml"
    ACCESS_ROUTING_FILE="$WORK/opt/routing.yaml"
    ROLE=server BACKEND=paqet ENCRYPTION_KEY=serverkey0123456 LISTEN_PORT=8443 LOCAL_IP=203.0.113.9
    KCP_BLOCK=aes-128-gcm
    save_settings
    generate_paqet_yaml "$WORK/opt/config.yaml"
    fake_paqet
    is_paqet_running() { return 1; }
    ASSUME_YES=true
}

@test "users.yaml round-trips users and VPN outbounds" {
    server_env
    _access_write_users "$(printf 'reza\tk1k1k1k1k1\tproton\nsara\tk2k2k2k2k2\tdirect')" "$(printf 'proton\tproton\t10.2.0.1:53\nmullvad\twg-m\t')"
    grep -qx '  - {name: "reza", key: "k1k1k1k1k1", outbound: "proton"}' "$ACCESS_USERS_FILE"
    grep -qx '  - {name: "proton", type: "direct", interface: "proton", dns: "10.2.0.1:53"}' "$ACCESS_USERS_FILE"
    grep -qx '  - {name: "mullvad", type: "direct", interface: "wg-m"}' "$ACCESS_USERS_FILE"
    [ "$(_access_users | cut -f1 | tr '\n' ' ')" = "reza sara " ]
    [ "$(_access_users | awk -F'\t' '$1 == "reza" {print $3}')" = "proton" ]
    [ "$(_access_vpns | awk -F'\t' '$1 == "proton" {print $3}')" = "10.2.0.1:53" ]
    [ "$(_access_vpns | awk -F'\t' '$1 == "mullvad" {print $2 "|" $3}')" = "wg-m|" ]
    [ "$(_access_user_count)" = 2 ]
    [ "$(stat -c %a "$ACCESS_USERS_FILE")" = 600 ]
    _access_write_users "" ""
    grep -qx 'users: \[\]' "$ACCESS_USERS_FILE"
    grep -qx 'outbounds: \[\]' "$ACCESS_USERS_FILE"
    [ "$(_access_user_count)" = 0 ]
}

@test "update and rollback refuse a paqet build without multi-user support while users exist" {
    server_env
    printf '#!/bin/bash\n[ "$1" = check ] && exit 2\nexit 0\n' > "$WORK/old-paqet"
    chmod +x "$WORK/old-paqet"
    # no users: any build is fine
    _access_binary_ok "$WORK/old-paqet"
    _access_write_users "$(printf 'a\tkkkkkkkkkk\tdirect')" ""
    _access_sync_config
    ! _access_binary_ok "$WORK/old-paqet"
    _access_binary_ok "$WORK/opt/bin/paqet"
}

@test "access_file is added to config.yaml only for a paqet server with access files" {
    server_env
    ! grep -q '^access_file:' "$WORK/opt/config.yaml"
    _access_write_users "$(printf 'a\tkkkkkkkkkk\tdirect')" ""
    _access_sync_config
    grep -qx "access_file: \[\"$WORK/opt/users.yaml\"\]" "$WORK/opt/config.yaml"
    _access_routing_template
    _access_sync_config
    _access_sync_config
    [ "$(grep -c '^access_file:' "$WORK/opt/config.yaml")" = 1 ]
    grep -qx "access_file: \[\"$WORK/opt/users.yaml\", \"$WORK/opt/routing.yaml\"\]" "$WORK/opt/config.yaml"
    # everything else is untouched
    grep -qx '    block: "aes-128-gcm"' "$WORK/opt/config.yaml"
    grep -qx '    key: "serverkey0123456"' "$WORK/opt/config.yaml"
    # regeneration keeps it
    generate_paqet_yaml "$WORK/opt/config.yaml"
    grep -q '^access_file: ' "$WORK/opt/config.yaml"
    # a client never gets it
    ROLE=client generate_paqet_yaml "$WORK/client.yaml"
    ! grep -q '^access_file:' "$WORK/client.yaml"
    rm -f "$WORK/opt/users.yaml" "$WORK/opt/routing.yaml"
    _access_sync_config
    ! grep -q '^access_file:' "$WORK/opt/config.yaml"
}

@test "user add, set, rekey and del keep files valid and refuse bad input" {
    server_env
    run user_add reza --outbound nope
    [ "$status" -ne 0 ]
    [[ "$output" == *"No outbound named nope"* ]]
    run user_add "bad name"
    [ "$status" -eq 2 ]
    run user_add default
    [ "$status" -eq 2 ]
    run user_add reza --key serverkey0123456
    [ "$status" -eq 2 ]

    run user_add reza
    echo "$output"
    [ "$status" -eq 0 ]
    [[ "$output" == *"f00dfeedf00dfeedf00dfeedf00dfeed"* ]]
    [[ "$output" == *"aes-128-gcm"* ]]
    [[ "$output" == *"203.0.113.9:8443"* ]]
    grep -qx '  - {name: "reza", key: "f00dfeedf00dfeedf00dfeedf00dfeed", outbound: "direct"}' "$ACCESS_USERS_FILE"
    grep -q '^access_file: ' "$WORK/opt/config.yaml"
    [ -f "$ACCESS_ROUTING_FILE" ]

    run user_add reza
    [ "$status" -ne 0 ]
    [[ "$output" == *"already exists"* ]]

    # the client string carries the user's key, not the server's
    uri=$(JSON_OUTPUT=true user_show reza | sed 's/.*"uri":"\([^"]*\)".*/\1/')
    printf '%s' "${uri#paqet://}" | base64 -d | grep -q '|f00dfeedf00dfeedf00dfeedf00dfeed|'

    _access_write_users "$(_access_users)" "$(printf 'proton\tproton\t')"
    run user_set reza outbound=proton
    [ "$status" -eq 0 ]
    [ "$(_access_users | awk -F'\t' '$1 == "reza" {print $3}')" = proton ]

    # routing.yaml outbounds count too
    printf 'outbounds:\n  - {name: xray, type: socks5, addr: "127.0.0.1:10808"}\nrules: []\n' > "$ACCESS_ROUTING_FILE"
    run user_set reza outbound=xray
    [ "$status" -eq 0 ]

    run user_del reza
    [ "$status" -eq 0 ]
    [ "$(_access_user_count)" = 0 ]
    run user_del reza
    [ "$status" -ne 0 ]
}

@test "a change paqet rejects is rolled back" {
    server_env
    user_add reza >/dev/null
    cp "$ACCESS_USERS_FILE" "$WORK/users.before"
    cp "$WORK/opt/config.yaml" "$WORK/config.before"
    echo "# INVALID" > "$ACCESS_ROUTING_FILE"
    run user_add sara
    [ "$status" -ne 0 ]
    [[ "$output" == *"paqet rejected"* ]]
    cmp "$ACCESS_USERS_FILE" "$WORK/users.before"
    cmp "$WORK/opt/config.yaml" "$WORK/config.before"
    [ -z "$(ls -d "$WORK"/opt/.access-backup.* 2>/dev/null)" ]
}

@test "egress guard allows what outbounds reach themselves, before the deny ranges" {
    server_env
    _access_write_users "$(printf 'a\tkkkkkkkkkk\tdirect')" ""
    _access_sync_config
    : > "$WORK/resolv.conf"
    _EGRESS_RESOLV_CONF="$WORK/resolv.conf"
    EGRESS_ALLOW=""
    iptables() { echo "$*" >> "$WORK/v4"; }
    _egress_build_family iptables
    chain=$(grep -- "-A PAQCTL_EGRESS " "$WORK/v4" | sed 's/^-w -A PAQCTL_EGRESS //')
    echo "$chain"
    grep -qx -- "-d 127.0.0.1 -p tcp --dport 10808 -j RETURN" <<< "$chain"
    grep -qx -- "-d 127.0.0.1 -p udp -j RETURN" <<< "$chain"
    grep -qx -- "-d 10.2.0.1 -p udp --dport 53 -j RETURN" <<< "$chain"
    allow=$(grep -n -- "-d 10.2.0.1 -p udp --dport 53 -j RETURN" <<< "$chain" | cut -d: -f1)
    deny=$(grep -n -- "-d 10.0.0.0/8 -j PAQCTL_EGRESS_DENY" <<< "$chain" | cut -d: -f1)
    [ "$allow" -lt "$deny" ]
}

@test "no access targets without access files" {
    server_env
    [ -z "$(_access_egress_targets)" ]
}

@test "WireGuard configs get Table = off and a keepalive, and lose their DNS line" {
    load_paqctl
    cat > "$WORK/in.conf" << 'CONF'
[Interface]
PrivateKey = abc=
Address = 10.2.0.2/32, 2a07:b944::2:2/128
DNS = 10.2.0.1, 2a07:b944::2:1
Table = auto

[Peer]
PublicKey = def=
AllowedIPs = 0.0.0.0/0, ::/0
Endpoint = 185.0.0.1:51820
CONF
    dns=$(_vpn_prepare_conf "$WORK/in.conf" "$WORK/out.conf")
    cat "$WORK/out.conf"
    [ "$dns" = "10.2.0.1" ]
    ! grep -qi '^dns' "$WORK/out.conf"
    [ "$(grep -c '^Table = off$' "$WORK/out.conf")" = 1 ]
    ! grep -q 'Table = auto' "$WORK/out.conf"
    # Table = off sits in [Interface], before [Peer]
    [ "$(grep -n '^Table = off' "$WORK/out.conf" | cut -d: -f1)" -lt "$(grep -n '^\[Peer\]' "$WORK/out.conf" | cut -d: -f1)" ]
    grep -qx 'Endpoint = 185.0.0.1:51820' "$WORK/out.conf"
    [ "$(tail -1 "$WORK/out.conf")" = "PersistentKeepalive = 25" ]

    # an existing keepalive is kept, not doubled
    printf '[Interface]\nPrivateKey = x\n[Peer]\nPersistentKeepalive = 15\nEndpoint = e:1\n' > "$WORK/ka.conf"
    _vpn_prepare_conf "$WORK/ka.conf" "$WORK/ka.out" >/dev/null
    [ "$(grep -ci 'keepalive' "$WORK/ka.out")" = 1 ]
    grep -qx 'PersistentKeepalive = 15' "$WORK/ka.out"

    printf '[Interface]\nPrivateKey = x\n' > "$WORK/only.conf"
    dns=$(_vpn_prepare_conf "$WORK/only.conf" "$WORK/only.out")
    [ -z "$dns" ]
    [ "$(tail -1 "$WORK/only.out")" = "Table = off" ]
}

@test "user add refuses a cipher that cannot tell users apart" {
    server_env
    KCP_BLOCK=aes
    save_settings
    generate_paqet_yaml "$WORK/opt/config.yaml"
    run user_add reza
    [ "$status" -ne 0 ]
    [[ "$output" == *"aes-128-gcm"* ]]
    [ ! -f "$ACCESS_USERS_FILE" ]
}

@test "multi-user name, key and interface validation" {
    load_paqctl
    _access_valid_name reza
    _access_valid_name "a.b_c-1"
    ! _access_valid_name "-x"
    ! _access_valid_name 'a"b'
    ! _access_valid_name ""
    _access_valid_key f00dfeedf00dfeed
    _access_valid_key "abc+/=defgh"
    ! _access_valid_key 'has"quote'
    ! _access_valid_key short
    _access_valid_iface proton
    _access_valid_iface wg-fi-1
    ! _access_valid_iface Proton
    ! _access_valid_iface sixteen-chars-xx
}

# config.yaml has this KCP mode
yaml_mode_is() { grep -qx "    mode: \"$1\"" "$INSTALL_DIR/config.yaml"; }

# Common paqet settings, saved and generated like an existing server
setup_paqet_server() {
    load_paqctl
    INSTALL_DIR="$WORK/opt"; GFK_DIR="$WORK/opt/gfk"
    BACKEND=paqet ROLE=server LISTEN_PORT=8443 INTERFACE=eth0 LOCAL_IP=203.0.113.5
    GATEWAY_MAC=aa:bb:cc:dd:ee:ff ENCRYPTION_KEY=0123456789abcdef
    unset KCP_MODE KCP_PREV_MODE KCP_PROFILE KCP_BLOCK KCP_NODELAY KCP_INTERVAL KCP_RESEND KCP_NOCONGESTION
    generate_paqet_yaml "$INSTALL_DIR/config.yaml"
}

@test "gaming profile runs fast3 and leaving it restores the mode it replaced" {
    setup_paqet_server
    for mode in fast fast2 normal; do
        KCP_PROFILE=standard KCP_MODE="" KCP_PREV_MODE=""
        generate_paqet_yaml "$WORK/opt/new.yaml"
        sed "s/^    mode: .*/    mode: \"$mode\"/" "$WORK/opt/new.yaml" > "$INSTALL_DIR/config.yaml"

        # picked twice: must not remember its own fast3
        for _ in 1 2; do
            _set_kcp_profile gaming
            save_settings; KCP_MODE="" KCP_PREV_MODE="" KCP_PROFILE=""; _load_settings
            _write_paqet_config
            yaml_mode_is fast3
        done
        _set_kcp_profile highloss
        save_settings; _load_settings; _write_paqet_config
        yaml_mode_is "$mode"
        [ -z "$KCP_PREV_MODE" ]
        [ "$KCP_PROFILE" = highloss ]
    done
}

@test "non-gaming profiles keep the mode, cipher and key of an existing server" {
    setup_paqet_server
    sed -i 's/mode: "fast"/mode: "fast2"/; s/block: "aes"/block: "aes-128-gcm"/' "$INSTALL_DIR/config.yaml"
    for p in standard cdntunnel highloss; do
        _set_kcp_profile "$p"; save_settings; _load_settings; _write_paqet_config
        yaml_mode_is fast2
    done
    # a fast3 the user set themselves is not undone either
    KCP_MODE=fast3; _set_kcp_profile standard; [ "$KCP_MODE" = fast3 ]
    # ... nor lost by a visit to gaming
    _set_kcp_profile gaming; _set_kcp_profile standard; [ "$KCP_MODE" = fast3 ]
    grep -qx '    block: "aes-128-gcm"' "$INSTALL_DIR/config.yaml"
    grep -qx '    key: "0123456789abcdef"' "$INSTALL_DIR/config.yaml"
}

@test "a server with an old gaming profile keeps its mode when regenerated" {
    setup_paqet_server
    KCP_PROFILE=gaming KCP_NODELAY=1 KCP_INTERVAL=10 KCP_RESEND=2 KCP_NOCONGESTION=1
    save_settings; _load_settings; _write_paqet_config
    yaml_mode_is fast
    _set_kcp_profile standard; _write_paqet_config
    yaml_mode_is fast
}

@test "hand-written manual KCP values survive regeneration and a visit to gaming" {
    setup_paqet_server
    printf 'transport:\n  kcp:\n    mode: "manual"\n    nodelay: 1\n    interval: 15\n    resend: 3\n    nocongestion: 1\n    block: "aes"\n' > "$INSTALL_DIR/config.yaml"
    KCP_NODELAY=0 KCP_INTERVAL=20 KCP_RESEND=2 KCP_NOCONGESTION=0
    check_manual() {
        yaml_mode_is manual
        for l in "nodelay: 1" "interval: 15" "resend: 3" "nocongestion: 1"; do
            grep -qx "    $l" "$INSTALL_DIR/config.yaml" || return 1
        done
    }
    _write_paqet_config; check_manual
    _set_kcp_profile gaming; save_settings; _load_settings; _write_paqet_config; yaml_mode_is fast3
    ! grep -q 'nodelay:' "$INSTALL_DIR/config.yaml"
    _set_kcp_profile standard; save_settings; _load_settings; _write_paqet_config; check_manual
}

@test "manual mode never turns KCP's congestion window on by default" {
    setup_paqet_server
    backup_config() { return 1; }
    is_running() { return 1; }
    mkdir -p "$INSTALL_DIR/bin"; touch "$INSTALL_DIR/bin/paqet"
    # defaults as stored by older versions
    KCP_NODELAY=0 KCP_INTERVAL=20 KCP_RESEND=2 KCP_NOCONGESTION=0 KCP_PREV_MODE=fast2
    config_set KCP_MODE=manual
    grep -qx '    nocongestion: 2' "$INSTALL_DIR/config.yaml"
    [ -z "$KCP_PREV_MODE" ]
    # a server that already runs manual keeps what it has
    KCP_NOCONGESTION=0
    config_set KCP_MODE=manual
    grep -qx '    nocongestion: 0' "$INSTALL_DIR/config.yaml"
    unset KCP_NODELAY KCP_INTERVAL KCP_RESEND KCP_NOCONGESTION
    save_settings
    grep -qx 'KCP_NOCONGESTION="2"' "$INSTALL_DIR/settings.conf"
}

@test "tuning restarts the running service and only claims success when it worked" {
    setup_paqet_server
    mkdir -p "$INSTALL_DIR/bin"; touch "$INSTALL_DIR/bin/paqet"
    RUNNING=0 RESTART=0
    is_running() { return $RUNNING; }
    restart_paqet() { echo RESTARTED; return $RESTART; }
    KCP_MTU=1250
    run _apply_tuning "Applied"
    [ "$status" -eq 0 ]
    [[ "$output" == *RESTARTED*"service restarted!"* ]]
    grep -qx '    mtu: 1250' "$INSTALL_DIR/config.yaml"

    RESTART=1
    run _apply_tuning "Applied"
    [ "$status" -eq 1 ]
    [[ "$output" != *"service restarted!"* ]]

    # stopped stays stopped, unless asked to start
    RESTART=0 RUNNING=1
    run _apply_tuning "Applied"
    [ "$status" -eq 0 ]
    [[ "$output" != *RESTARTED* && "$output" == *"not running"* ]]
    run _apply_tuning "Applied" --start
    [[ "$output" == *RESTARTED* ]]

    # a config that cannot be written is not reported as applied
    RUNNING=0 KCP_BLOCK=bogus
    run _apply_tuning "Applied"
    [ "$status" -eq 1 ]
    [[ "$output" != *RESTARTED* ]]
    grep -qx '    mtu: 1250' "$INSTALL_DIR/config.yaml"
}

@test "tuning writes the gfw-knocker config and starting both backends reports a failure" {
    setup_paqet_server
    mkdir -p "$INSTALL_DIR/bin" "$GFK_DIR"; touch "$GFK_DIR/quic_server.py"
    BACKEND=gfw-knocker
    rm "$INSTALL_DIR/config.yaml"
    is_running() { return 0; }
    generate_gfk_config() { touch "$GFK_DIR/written"; }
    restart_paqet() { :; }
    _apply_tuning "Applied"
    [ -f "$GFK_DIR/written" ]
    [ ! -f "$INSTALL_DIR/config.yaml" ]

    touch "$INSTALL_DIR/bin/paqet"
    is_paqet_running() { return 1; }
    is_gfk_running() { return 1; }
    start_paqet_backend() { return 0; }
    start_gfk_backend() { return 1; }
    run start_paqet
    [ "$status" -eq 1 ]
    start_gfk_backend() { return 0; }
    start_paqet
}

@test "updating one setting keeps settings.conf private" {
    load_paqctl
    umask 022
    printf 'ENCRYPTION_KEY="secret"\nPAQET_VERSION="v1"\n' > "$WORK/opt/settings.conf"
    chmod 600 "$WORK/opt/settings.conf"
    _safe_update_setting PAQET_VERSION v2 "$WORK/opt/settings.conf"
    grep -qx 'PAQET_VERSION="v2"' "$WORK/opt/settings.conf"
    [ "$(stat -c %a "$WORK/opt/settings.conf")" = 600 ]
}

@test "backup and restore include users and routing" {
    load_paqctl
    INSTALL_DIR="$WORK/opt" BACKUP_DIR="$WORK/opt/backups"
    is_running() { return 1; }
    chown() { :; }
    ASSUME_YES=true
    _confirm() { return 0; }
    echo 'access_file: ["users.yaml", "routing.yaml"]' > "$INSTALL_DIR/config.yaml"
    echo 'users: old' > "$INSTALL_DIR/users.yaml"
    echo 'rules: old' > "$INSTALL_DIR/routing.yaml"
    bk=$(backup_config --quiet)
    echo 'users: new' > "$INSTALL_DIR/users.yaml"
    rm "$INSTALL_DIR/routing.yaml"
    restore_config "$bk"
    grep -qx 'users: old' "$INSTALL_DIR/users.yaml"
    grep -qx 'rules: old' "$INSTALL_DIR/routing.yaml"
    [ "$(stat -c %a "$INSTALL_DIR/users.yaml")" = 600 ]
}

@test "config set refuses values paqet rejects" {
    load_paqctl
    _config_validate KCP_MTU 1500
    run _config_validate KCP_MTU 1501; [ "$status" -eq 1 ]
    _config_validate KCP_SOCKBUF 104857600
    run _config_validate KCP_SOCKBUF 104857601; [ "$status" -eq 1 ]
}

@test "config set KCP_MTU also updates the gfw-knocker config" {
    setup_paqet_server
    backup_config() { return 1; }
    is_running() { return 1; }
    mkdir -p "$GFK_DIR"; touch "$GFK_DIR/quic_server.py"
    BACKEND=gfw-knocker GFK_SERVER_IP=203.0.113.5 GFK_AUTH_CODE=abcd1234
    config_set KCP_MTU=1234
    grep -qE '^quic_mtu *= *1234' "$GFK_DIR/parameters.py"
}

@test "a paqet update that does not run is undone and the service comes back" {
    load_paqctl
    INSTALL_DIR="$WORK/opt" BACKUP_DIR="$WORK/opt/backups" PAQET_VERSION=v1.0.0
    mkdir -p "$INSTALL_DIR/bin" "$WORK/new"
    printf '#!/bin/sh\necho old\n' > "$INSTALL_DIR/bin/paqet"; chmod +x "$INSTALL_DIR/bin/paqet"
    { printf '#!/bin/sh\nexit 1\n'; head -c 4000 /dev/urandom | base64; } > "$WORK/new/paqet_linux_arm32"
    tar -czf "$WORK/new.tar.gz" -C "$WORK/new" paqet_linux_arm32
    uname() { echo armv7l; }   # released, but refused by older updates
    curl() {
        while [ $# -gt 0 ]; do [ "$1" = "-o" ] && { cp "$WORK/new.tar.gz" "$2"; return; }; shift; done
    }
    is_running() { return 0; }
    stop_paqet() { echo STOPPED; }
    start_paqet() { echo STARTED; }
    run _download_and_install_binary v2.0.0
    echo "$output"
    [ "$status" -eq 1 ]
    [[ "$output" == *STOPPED*STARTED* ]]
    [ "$("$INSTALL_DIR/bin/paqet")" = old ]
}

@test "script downloads fail on HTTP errors instead of saving the error page" {
    run grep -rnE 'curl -s?L ' "$ROOT/src/lib" "$ROOT/src/management" "$ROOT/src/installer"
    echo "$output"
    [ -z "$(grep -vE -- '--fail|^[^:]*:[0-9]+:#' <<< "$output")" ]
}

@test "the Telegram daemon can tell whether the service is running" {
    load_paqctl
    INSTALL_DIR="$WORK/opt"
    telegram_generate_notify_script
    bash -n "$INSTALL_DIR/paqctl-telegram.sh"
    printf 'BACKEND="paqet"\nROLE="server"\nTELEGRAM_BOT_TOKEN="1:a"\nTELEGRAM_CHAT_ID="1"\n' > "$INSTALL_DIR/settings.conf"
    # its functions only, without the polling loop
    sed '/^# Alert state/,$d' "$INSTALL_DIR/paqctl-telegram.sh" > "$WORK/daemon.sh"
    cat >> "$WORK/daemon.sh" << 'SH'
get_main_pid() { echo "$FAKE_PID"; }
ps() { :; }
build_report
SH
    FAKE_PID=123 run bash "$WORK/daemon.sh"
    [[ "$output" == *"Status: Running"* ]]
    FAKE_PID="" run bash "$WORK/daemon.sh"
    [[ "$output" == *"Status: Stopped"* ]]
    [[ "$output" != *"not found"* ]]
}

@test "mktemp templates end in X (BusyBox accepts nothing after them)" {
    ! grep -rnE 'mktemp[^)]*XXX[^"X)]' "$ROOT/src"
}
