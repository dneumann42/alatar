if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/dispatch.sh: source this file, do not execute it" >&2
    exit 1
fi

_alatar_lib_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
_alatar_commands_file="${BASH_SOURCE[1]:-${BASH_SOURCE[0]}}"

if ! declare -F _function_def >/dev/null 2>&1; then
    source "$_alatar_lib_dir/base.sh"
fi

function alatar_lib_init {
    _alatar_commands_file="$(cd -- "$(dirname -- "$1")" && pwd)/$(basename -- "$1")"
}

function _fn_for_path {
    [[ $1 ]] || return
    case $1 in
        *_*) echo "${1}_subcommand" ;;
        *) echo "${1}_command" ;;
    esac
}

function _child_names {
    local names
    names="$(declare -F | cut -d' ' -f3)"
    case $1 in
        '') printf '%s\n' "$names" | grep '_command$' | sed 's/_command$//' | grep -v _ ;;
        *) printf '%s\n' "$names" | grep "^$1_.*_subcommand$" | sed "s/^$1_//; s/_subcommand$//" | grep -v _ ;;
    esac
}

function _help_lines {
    local fn=$1 file lineno
    for file in "$_alatar_commands_file" "$_alatar_lib_dir"/*.sh; do
        [[ -f $file ]] || continue
        lineno="$(_function_def "$fn" "$file")"
        [[ $lineno ]] || continue
        _comment_block "$file" "$lineno"
        return 0
    done
}

function _summary {
    _help_lines "$1" | grep -m1 -E '[^ \t]' || true
}

function _show_help {
    local path=$1 doc="" child cfn summ width
    [[ $path ]] && doc="$(_help_lines "$(_fn_for_path "$path")")"
    local -a children=()
    mapfile -t children < <(_child_names "$path" | sort)
    if grep -q '^Usage:' <<<"$doc"; then
        printf '%s\n' "$doc"
    else
        case $path in
            '') echo "Usage: alatar <command> [arguments]" ;;
            *) if ((${#children[@]})); then
                   echo "Usage: alatar ${path//_/ } <command> [arguments]"
               else
                   echo "Usage: alatar ${path//_/ } [arguments]"
               fi ;;
        esac
        if [[ $doc ]]; then echo; printf '%s\n' "$doc"; fi
    fi
    ((${#children[@]})) || return 0
    printf '%s\n' "${children[@]}" | grep -qx help || children+=(help)
    width="$(printf '%s\n' "${children[@]}" | wc -L)"
    echo; echo "Commands:"
    for child in "${children[@]}"; do
        cfn="$(_fn_for_path "${path:+${path}_}${child}")"
        summ=""
        declare -F "$cfn" >/dev/null 2>&1 && summ="$(_summary "$cfn")"
        [[ $child == help && -z $summ ]] && summ="$(_summary help_command)"
        if [[ $summ ]]; then
            printf '  %-*s  %s\n' "$width" "$child" "$summ"
        else
            printf '  %s\n' "$child"
        fi
    done
    echo
    if [[ $path ]]; then
        echo "Run 'alatar ${path//_/ } help <command>' for more information."
    else
        echo "Run 'alatar help <command>' for more information."
    fi
}

function _unknown_command {
    local parent=""
    [[ $1 == *_* ]] && parent=${1%_*}
    echo "Unknown command: ${1//_/ }" >&2
    _show_help "$parent" >&2
}

function _help_for_args {
    local joined=$1 arg
    shift
    for arg in "$@"; do joined+="${joined:+_}$arg"; done
    if [[ $joined ]] && ! declare -F "$(_fn_for_path "$joined")" >/dev/null 2>&1; then
        _unknown_command "$joined"
        return 2
    fi
    _show_help "$joined"
}

function raw_dispatcher {
    local path=$1 fn
    shift
    case ${1:-} in
        -h|--help) _show_help "$path"; return ;;
        help) shift; _help_for_args "$path" "$@"; return $? ;;
    esac
    fn="$(_fn_for_path "$path")"
    if [[ ! $fn ]] || ! declare -F "$fn" >/dev/null 2>&1; then
        _unknown_command "$path"
        return 2
    fi
    "$fn" "$@"
}

function sub_dispatcher {
    local parent=$1
    shift
    case ${1:-} in
        '') _show_help "$parent" >&2; return 2 ;;
        -h|--help|help) raw_dispatcher "$parent" "$@" ;;
        *) local sub=$1; shift; raw_dispatcher "${parent}_${sub}" "$@" ;;
    esac
}

function dispatcher {
    case ${1:-} in
        '') _show_help "" >&2; return 2 ;;
        -h|--help) _show_help "" ;;
        help) shift; _help_for_args "" "$@" ;;
        *) local cmd=$1; shift; raw_dispatcher "$cmd" "$@" ;;
    esac
}