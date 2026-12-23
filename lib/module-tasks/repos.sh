if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/module-tasks/repos.sh: source this file, do not execute it" >&2
    exit 1
fi

function module_exec_repos { echo "REPOS!!!"; }
function module_status_repos { _module_status_marker "$@"; }