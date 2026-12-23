if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/module-tasks/packages.sh: source this file, do not execute it" >&2
    exit 1
fi

function module_exec_packages { echo "PACKAGES!!!"; }
function module_status_packages { _module_status_marker "$@"; }