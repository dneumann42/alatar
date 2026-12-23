if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/director.sh: source this file, do not execute it" >&2
    exit 1
fi

# Talk to the director.
#
# Usage: alatar director [name]
function director_command {
    if [[ $# -gt 1 ]]; then
        echo "director: expected at most one [name]" >&2
        echo "Try 'alatar director --help'." >&2
        return 2
    fi
    case ${1:-} in
        -*)
            echo "Unknown option: $1" >&2
            echo "Try 'alatar director --help'." >&2
            return 2
            ;;
    esac
    if [[ $# -eq 1 ]]; then
        echo "DIRECTOR! $1"
    else
        echo "DIRECTOR!"
    fi
}