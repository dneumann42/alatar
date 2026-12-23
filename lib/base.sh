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

function _sudo {
    ((EUID == 0)) && { "$@"; return; }
    sudo -v || return $?
    sudo "$@"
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
function _expand_path {
    local path=$1 base=$2 out="" c name tab=$'\t'
    local -i i j
    case $path in
        '~') path=$HOME ;;
        '~/'*) path=$HOME/${path:2} ;;
    esac
    for ((i = 0; i < ${#path}; i++)); do
        c=${path:i:1}
        if [[ $c == '$' ]]; then
            if [[ ${path:i+1:1} == '{' ]]; then
                name=""
                j=$((i + 2))
                while ((j < ${#path})) && [[ ${path:j:1} != '}' ]]; do
                    name+=${path:j:1}
                    j=$((j + 1))
                done
                out+=${!name:-}
                i=$j
            else
                name=""
                j=$((i + 1))
                while ((j < ${#path})) && [[ ${path:j:1} == [A-Za-z0-9_] ]]; do
                    name+=${path:j:1}
                    j=$((j + 1))
                done
                if [[ -n $name ]]; then
                    out+=${!name:-}
                    i=$((j - 1))
                else
                    out+='$'
                fi
            fi
        else
            out+=$c
        fi
    done
    case $out in
        /*) printf '%s\n' "$out" ;;
        *) printf '%s/%s\n' "$base" "$out" ;;
    esac
}
