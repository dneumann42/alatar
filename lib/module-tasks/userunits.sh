if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/module-tasks/userunits.sh: source this file, do not execute it" >&2
    exit 1
fi

function module_exec_userunits {
    _kv_records_load "$1" _userunit unit
    local u
    for u in "${_userunit_unit[@]}"; do
        if ! _valid_unit_name "$u"; then
            echo "module userunits: invalid systemd unit name '$u'" >&2
            return 1
        fi
        systemctl --user enable "$u" || return 1
    done
}

function module_status_userunits {
    _kv_records_load "$1" _userunit unit
    local u
    for u in "${_userunit_unit[@]}"; do
        if ! _valid_unit_name "$u"; then
            printf '%s\n' failed
            return 1
        fi
        if ! _unit_enabled user "$u"; then
            printf '%s\n' pending
            return 1
        fi
    done
    printf '%s\n' done
}