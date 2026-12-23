if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/module-tasks/userunits.sh: source this file, do not execute it" >&2
    exit 1
fi

function _userunits_load {
    _userunit_names=()
    local key value line
    while IFS= read -r line || [[ -n $line ]]; do
        key=${line%%$'\t'*}
        value=${line#*$'\t'}
        case $key in
            unit) _userunit_names+=("$value") ;;
            '') [[ -n $value ]] && _userunit_names+=("$value") ;;
        esac
    done < <(_kv_parse "$1")
}

function module_exec_userunits {
    _userunits_load "$1"
    local u
    for u in "${_userunit_names[@]}"; do
        if ! _sysunit_valid "$u"; then
            echo "module userunits: invalid systemd unit name '$u'" >&2
            return 1
        fi
        systemctl --user enable "$u" || return 1
    done
}

function module_status_userunits {
    _userunits_load "$1"
    local u enabled
    for u in "${_userunit_names[@]}"; do
        if ! _sysunit_valid "$u"; then
            printf '%s\n' failed
            return 1
        fi
        enabled="$(systemctl --user is-enabled "$u" 2>/dev/null)"
        case $enabled in
            enabled|enabled-runtime|static|alias) ;;
            *)
                printf '%s\n' pending
                return 1
                ;;
        esac
    done
    printf '%s\n' done
}