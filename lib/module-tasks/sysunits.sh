if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/module-tasks/sysunits.sh: source this file, do not execute it" >&2
    exit 1
fi

function _sysunits_load {
    _sysunit_names=()
    local key value line
    while IFS= read -r line || [[ -n $line ]]; do
        key=${line%%$'\t'*}
        value=${line#*$'\t'}
        case $key in
            unit) _sysunit_names+=("$value") ;;
            '') [[ -n $value ]] && _sysunit_names+=("$value") ;;
        esac
    done < <(_kv_parse "$1")
}

function _sysunit_valid {
    case $1 in
        *.service|*.socket|*.target|*.timer|*.path|*.mount|*.swap|*.slice) ;;
        *) return 1 ;;
    esac
    case $1 in
        *[!A-Za-z0-9._@-]*) return 1 ;;
    esac
    [[ -n ${1%%.*} ]]
}

function _sysunit_satisfied {
    local enabled
    enabled="$(systemctl is-enabled "$1" 2>/dev/null)"
    case $enabled in
        enabled|enabled-runtime|static|alias) ;;
        *) return 1 ;;
    esac
    [[ $(systemctl is-active "$1" 2>/dev/null) == active ]]
}

function module_exec_sysunits {
    _sysunits_load "$1"
    local u
    for u in "${_sysunit_names[@]}"; do
        if ! _sysunit_valid "$u"; then
            echo "module sysunits: invalid systemd unit name '$u'" >&2
            return 1
        fi
        _sysunit_satisfied "$u" && continue
        _sudo systemctl enable --now "$u" || return 1
    done
}

function module_status_sysunits {
    _sysunits_load "$1"
    local u
    for u in "${_sysunit_names[@]}"; do
        if ! _sysunit_valid "$u"; then
            printf '%s\n' failed
            return 1
        fi
        if ! _sysunit_satisfied "$u"; then
            printf '%s\n' pending
            return 1
        fi
    done
    printf '%s\n' done
}