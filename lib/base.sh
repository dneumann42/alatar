if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/base.sh: source this file, do not execute it" >&2
    exit 1
fi

function _has_fn {
    declare -F "$1" >/dev/null 2>&1
}

function _one_arg {
    local cmd=$1
    shift
    [[ $# -eq 1 ]] && return 0
    echo "$cmd: expected exactly one <name>" >&2
    echo "Try 'alatar $cmd --help'." >&2
    return 2
}

function _have_tty {
    (true < /dev/tty) 2>/dev/null
}

function _sudo {
    ((EUID == 0)) && { "$@"; return; }
    if _have_tty && command -v sudo >/dev/null 2>&1; then
        sudo -v || return $?
        if [[ -z ${_sudo_keepalive:-} ]]; then
            (while kill -0 $$ 2>/dev/null && sudo -n true 2>/dev/null; do sleep 60; done) >/dev/null 2>&1 &
            _sudo_keepalive=$!
        fi
        sudo "$@"
    elif command -v pkexec >/dev/null 2>&1; then
        pkexec "$@"
    else
        sudo "$@"
    fi
}

function _dedupe {
    nl -ba -s' ' | sort -k2 -s | uniq -f1 | sort -n | sed -E 's/^ *[0-9]+ //'
}
function _squeeze_blanks {
    sed -E 's/[ \t]+/ /g; s/^ //; s/ $//'
}

function _function_def {
    nl -ba -s' ' "$2" | sed -E 's/^ *[0-9]+ //' | _squeeze_blanks | grep -n -E "^(function )?$1( ?\(\) ?| ?)\{" | head -1 | cut -d: -f1
}

function _comment_block {
    local file=$1 n=$2
    ((n > 1)) || return 0
    sed -n "1,$((n - 1))p" "$file" | tac | sed -n '/^[ \t]*#/!q; p' | tac | sed -E 's/^[ \t]*#[ \t]?//'
}
function _expand_vars {
    local str=$1 out="" c name
    local -i i j
    for ((i = 0; i < ${#str}; i++)); do
        c=${str:i:1}
        if [[ $c == '$' ]]; then
            if [[ ${str:i+1:1} == '{' ]]; then
                name=""
                j=$((i + 2))
                while ((j < ${#str})) && [[ ${str:j:1} != '}' ]]; do
                    name+=${str:j:1}
                    j=$((j + 1))
                done
                i=$j
            else
                name=""
                j=$((i + 1))
                while ((j < ${#str})) && [[ ${str:j:1} == [A-Za-z0-9_] ]]; do
                    name+=${str:j:1}
                    j=$((j + 1))
                done
                if [[ -z $name ]]; then
                    out+='$'
                    continue
                fi
                i=$((j - 1))
            fi
            if [[ -n ${!name:-} ]]; then
                out+=${!name}
            else
                case $name in
                    ALATAR_MODULES_HOME) out+=$HOME/.config/alatar ;;
                    XDG_CONFIG_HOME) out+=$HOME/.config ;;
                    XDG_DATA_HOME) out+=$HOME/.local/share ;;
                    XDG_CACHE_HOME) out+=$HOME/.cache ;;
                esac
            fi
        else
            out+=$c
        fi
    done
    printf '%s
' "$out"
}

function _expand_path {
    local path=$1 base=$2 out
    case $path in
        '~') path=$HOME ;;
        '~/'*) path=$HOME/${path:2} ;;
    esac
    out="$(_expand_vars "$path")"
    case $out in
        /*) printf '%s
' "$out" ;;
        *) printf '%s/%s
' "$base" "$out" ;;
    esac
}

function _trim_spaces {
    _trimmed=$1
    while [[ $_trimmed == ' '* ]]; do _trimmed=${_trimmed:1}; done
    while [[ $_trimmed == *' ' ]]; do _trimmed=${_trimmed%?}; done
}

function _unit_enabled {
    local out
    if [[ $1 == user ]]; then
        out="$(systemctl --user is-enabled "$2" 2>/dev/null)"
    else
        out="$(systemctl is-enabled "$2" 2>/dev/null)"
    fi
    case $out in
        enabled|enabled-runtime|static|alias) return 0 ;;
        *) return 1 ;;
    esac
}

function _unit_active {
    local out
    if [[ $1 == user ]]; then
        out="$(systemctl --user is-active "$2" 2>/dev/null)"
    else
        out="$(systemctl is-active "$2" 2>/dev/null)"
    fi
    [[ $out == active ]]
}

function _valid_name {
    ((${#1} >= 1 && ${#1} <= 64)) || return 1
    case $1 in
        *[!A-Za-z0-9._+-]*) return 1 ;;
    esac
}

function _valid_unit_name {
    case $1 in
        *.service|*.socket|*.target|*.timer|*.path|*.mount|*.swap|*.slice) ;;
        *) return 1 ;;
    esac
    case $1 in
        *[!A-Za-z0-9._@-]*) return 1 ;;
    esac
    [[ -n ${1%%.*} ]]
}

function _pacman_unlock {
    if [[ -f /var/lib/pacman/db.lck ]] && ! pgrep -x pacman >/dev/null 2>&1; then
        _sudo rm -f /var/lib/pacman/db.lck
    fi
}
