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