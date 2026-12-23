if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/module-tasks/mimeapps.sh: source this file, do not execute it" >&2
    exit 1
fi

function _mimeapps_load {
    _mime_types=()
    _mime_defaults=()
    local out line rest type id
    out="$(_kv_commands "$1" 'mime:default')" || return 1
    while IFS= read -r line; do
        [[ -n $line ]] || continue
        rest=${line#*$'\t'}
        type=${rest%%$'\t'*}
        id=${rest#*$'\t'}
        _mime_types+=("$type")
        _mime_defaults+=("$id")
    done <<< "$out"
}

function module_exec_mimeapps {
    command -v xdg-mime >/dev/null 2>&1 || {
        echo "module mimeapps: xdg-mime not found" >&2
        return 1
    }
    _mimeapps_load "$1" || return 1
    local -i i
    for ((i = 0; i < ${#_mime_types[@]}; i++)); do
        xdg-mime default "${_mime_defaults[i]}" "${_mime_types[i]}" || return 1
    done
}

function module_status_mimeapps {
    _mimeapps_load "$1" || { printf '%s\n' failed; return 1; }
    local file="${XDG_CONFIG_HOME:-$HOME/.config}/mimeapps.list"
    if [[ ! -f $file ]]; then
        printf '%s\n' pending
        return 1
    fi
    local -A found=()
    local in_default=0 line key val
    while IFS= read -r line || [[ -n $line ]]; do
        case $line in
            '[Default Applications]') in_default=1; continue ;;
            '['*) in_default=0 ;;
        esac
        ((in_default)) || continue
        [[ $line == *=* ]] || continue
        key=${line%%=*}
        val=${line#*=}
        found[$key]=$val
    done < "$file"
    local -i i
    for ((i = 0; i < ${#_mime_types[@]}; i++)); do
        case ${found[${_mime_types[i]}]:-} in
            "${_mime_defaults[i]}"|"${_mime_defaults[i]};"*|*";${_mime_defaults[i]}"|*";${_mime_defaults[i]};"*) ;;
            *)
                printf '%s\n' pending
                return 1
                ;;
        esac
    done
    printf '%s\n' done
}