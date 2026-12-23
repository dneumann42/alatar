if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/module-tasks/sysunits.sh: source this file, do not execute it" >&2
    exit 1
fi

function module_exec_sysunits {
    _kv_records_load "$1" _sysunit unit
    local u
    for u in "${_sysunit_unit[@]}"; do
        if ! _valid_unit_name "$u"; then
            echo "module sysunits: invalid systemd unit name '$u'" >&2
            return 1
        fi
        if _unit_enabled system "$u" && _unit_active system "$u"; then continue; fi
        _sudo systemctl enable --now "$u" || return 1
    done
}

function module_status_sysunits {
    _kv_records_load "$1" _sysunit unit
    local u
    for u in "${_sysunit_unit[@]}"; do
        if ! _valid_unit_name "$u"; then
            printf '%s\n' failed
            return 1
        fi
        if ! _unit_enabled system "$u" || ! _unit_active system "$u"; then
            printf '%s\n' pending
            return 1
        fi
    done
    printf '%s\n' done
}