if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/install.sh: source this file, do not execute it" >&2
    exit 1
fi

# Install modules.
#
# Usage: alatar install [module...]
#
# With no arguments, installs every top-level module (dependencies
# first, via each module's deps). Named modules install with their
# dependencies. Already-done subtasks are skipped, so re-running
# install is cheap. Session units start at the end when a compositor
# session is live.
function install_command {
    local -a targets=()
    local name ref
    if (($#)); then
        for name in "$@"; do
            ref="$(_module_resolve "$name")" || return 1
            targets+=("$ref")
        done
    else
        while IFS= read -r name; do
            [[ $name == */* ]] || targets+=("$name")
        done < <(_module_all)
    fi
    for ref in "${targets[@]}"; do
        exec_entries "$ref" || {
            echo "alatar install: module $ref failed" >&2
            return 1
        }
    done
    if _has_fn _units_start_session; then
        _units_start_session || return 1
    fi
}