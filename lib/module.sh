if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/module.sh: source this file, do not execute it" >&2
    exit 1
fi

if ! declare -F _one_arg >/dev/null 2>&1; then
    source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base.sh"
fi

if ! _has_fn module_exec_packages; then
    for _module_task_file in "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"/module-tasks/*.sh; do
        source "$_module_task_file"
    done
    unset _module_task_file
fi

_module_exec_stack=()
_module_status_visiting=()

function _module_all {
    find "$ALATAR_MODULES_HOME" -type d \( -name '_*' -o -name '.*' \) -prune -o -type d -printf '%P\n' | grep -v '^$' | sort
}

function _module_find {
    local name=$1 ref
    case $name in
        ''|'..'|'../'*|*'/..'|'/'*) return 1 ;;
    esac
    case $name in
        _*|*/_*|.*|*/.*) return 1 ;;
    esac
    if [[ -d $ALATAR_MODULES_HOME/$name ]]; then
        printf '%s\n' "$name"
        return 0
    fi
    while IFS= read -r ref; do
        if [[ ${ref##*/} == "$name" ]]; then
            printf '%s\n' "$ref"
            return 0
        fi
    done < <(_module_all)
    return 1
}

function _module_resolve {
    local ref
    ref="$(_module_find "$1")" && { printf '%s\n' "$ref"; return 0; }
    echo "Unknown module: $1" >&2
    return 1
}

function _module_submodules {
    local dir="$ALATAR_MODULES_HOME/$1" sub
    [[ -d $dir ]] || return 0
    while IFS= read -r sub; do
        printf '%s/%s\n' "$1" "$sub"
    done < <(find "$dir" -mindepth 1 -maxdepth 1 -type d ! -name '_*' ! -name '.*' -printf '%P\n' | sort)
}

function _module_entry_kind {
    case $1 in
        deps|dependencies) printf '%s\n' deps ;;
        packages|files|repos|tidy|vars|sysunits|xdgdirs|mimeapps|userunits) printf '%s\n' "$1" ;;
        *.service|*.path|*.timer|*.target) printf '%s\n' units ;;
        *) return 1 ;;
    esac
}

# List installed modules.
#
# Usage: alatar module list [--all]
#
# Options:
#   --all    Also list disabled modules.
function module_list_subcommand {
    _module_all
}

# Install a module.
#
# Usage: alatar module add <name>
function module_add_subcommand {
    _one_arg "module add" "$@" || return
    mkdir -p "$ALATAR_MODULES_HOME/$1"
    local readme_content="# $1 module\n\nREADME goes here"
    cat <<< "$readme_content" > "$ALATAR_MODULES_HOME/$1/README.md"
}

function _module_deps_of {
    local file="$ALATAR_MODULES_HOME/$1/deps"
    [[ -f $file ]] || file="$ALATAR_MODULES_HOME/$1/dependencies"
    [[ -f $file ]] || return 0
    local tokens invalid dep
    tokens="$(sed 's/#.*//' "$file" | tr -s ' \t\n' '\n' | grep . || true)"
    [[ $tokens ]] || return 0
    invalid="$(printf '%s\n' "$tokens" | grep / || true)"
    if [[ $invalid ]]; then
        while IFS= read -r dep; do
            echo "module $1: ignoring invalid dependency name '$dep'" >&2
        done <<< "$invalid"
    fi
    printf '%s\n' "$tokens" | grep -v / | _dedupe
}

function _module_entry_list {
    local dir="$ALATAR_MODULES_HOME/$1" file name kind key s
    local -i dup
    local -a seen=()
    while IFS= read -r file; do
        name=${file##*/}
        case $name in '_'*|'.'*) continue ;; esac
        kind="$(_module_entry_kind "$name")" || continue
        if [[ $kind == units ]]; then key=$name; else key=$kind; fi
        dup=0
        for s in "${seen[@]}"; do [[ $s == "$key" ]] && dup=1; done
        ((dup)) && continue
        seen+=("$key")
        printf '%s\t%s\n' "$kind" "$file"
    done < <(find "$dir" -maxdepth 1 -type f | sort)
}

function _require_module {
    [[ -d $ALATAR_MODULES_HOME/$1 ]] && return 0
    echo "Unknown module: $1" >&2
    return 1
}


function _module_status_file {
    local cache_home="${ALATAR_CACHE_HOME:-${XDG_CACHE_HOME:-$HOME/.cache}}"
    printf '%s\n' "$cache_home/alatar/modules/$1/$2"
}

function _module_set_status {
    local file
    file="$(_module_status_file "$1" "$2")"
    mkdir -p -- "$(dirname -- "$file")" || return 1
    printf '%s\n' "$3" > "$file"
}

function _module_status_marker {
    local marker st
    marker="$(_module_status_file "$3" "$2")"
    if [[ -f $marker && ! $1 -nt $marker ]]; then
        st="$(cat -- "$marker")"
        case $st in
            done|failed)
                printf '%s\n' "$st"
                return 0
                ;;
        esac
    fi
    printf '%s\n' pending
}

function _module_entry_status {
    local module=$1 entry=$2 file=$3 st=""
    if _has_fn "module_status_$entry"; then
        st="$("module_status_$entry" "$file" "$entry" "$module")"
    else
        st="$(_module_status_marker "$file" "$entry" "$module")"
    fi
    case $st in
        done|pending|failed|partial)
            printf '%s\n' "$st"
            ;;
        *)
            echo "module $module: unknown status '$st' for $entry, treating as failed" >&2
            printf '%s\n' failed
            ;;
    esac
}

function module_status {
    local module=$1
    _require_module "$module" || { printf '%s\n' failed; return 1; }
    _module_status_visiting+=("$module")
    local list entry file st
    local -i any=0 any_done=0 any_pending=0 any_failed=0
    list="$(_module_entry_list "$module")"
    while IFS=$'\t' read -r entry file; do
        [[ -n $entry ]] || continue
        any=1
        st="$(_module_entry_status "$module" "$entry" "$file")"
        case $st in
            done) any_done=1 ;;
            failed) any_failed=1 ;;
            *) any_pending=1 ;;
        esac
    done <<< "$list"
    local sub
    while IFS= read -r sub; do
        any=1
        st="$(module_status "$sub")"
        case $st in
            done) any_done=1 ;;
            failed) any_failed=1 ;;
            *) any_pending=1; [[ $st == partial ]] && any_done=1 ;;
        esac
    done < <(_module_submodules "$module")
    unset '_module_status_visiting[-1]'
    local result
    if ((any_failed)); then
        result=failed
    elif ((any == 0 || any_pending == 0)); then
        result=done
    elif ((any_done)); then
        result=partial
    else
        result=pending
    fi
    printf '%s\n' "$result"
    [[ $result == done ]]
}

function module_status_deps {
    local module=$3 dep seen st ref result=done
    local -a deps=()
    mapfile -t deps < <(_module_deps_of "$module")
    for dep in "${deps[@]}"; do
        ref="$(_module_find "$dep")" || {
            echo "Unknown dependency module '$dep' of '$module'" >&2
            printf '%s\n' failed
            return 1
        }
        for seen in "${_module_status_visiting[@]}"; do
            if [[ $seen == "$ref" ]]; then
                echo "Dependency cycle detected at module: $ref" >&2
                printf '%s\n' failed
                return 1
            fi
        done
        st="$(module_status "$ref")"
        case $st in
            done) ;;
            failed) result=failed ;;
            *) [[ $result != failed ]] && result=pending ;;
        esac
    done
    printf '%s\n' "$result"
    [[ $result == done ]]
}

function module_status_tidy { _module_status_marker "$@"; }

function module_exec_tidy { echo "TIDY!!!"; }

function module_exec_deps {
    local module=$3 dep ref
    local -a deps=()
    mapfile -t deps < <(_module_deps_of "$module")
    for dep in "${deps[@]}"; do
        ref="$(_module_find "$dep")" || {
            echo "Unknown dependency module '$dep' of '$module'" >&2
            return 1
        }
        exec_entries "$ref" || return 1
    done
}

function _module_exec_entry {
    local module=$1 entry=$2 file=$3 st
    if ! _has_fn "module_exec_$entry"; then
        echo "Unknown module file: $(basename -- "$file")" >&2
        _module_set_status "$module" "$entry" failed || true
        return 1
    fi
    st="$(_module_entry_status "$module" "$entry" "$file" 2>/dev/null)"
    if [[ $st == done && $entry != vars ]]; then
        echo "module $module: $entry already done, skipping" >&2
        return 0
    fi
    if "module_exec_$entry" "$file" "$entry" "$module"; then
        _module_set_status "$module" "$entry" done ||
            echo "warning: could not record status for $module/$entry" >&2
        return 0
    fi
    _module_set_status "$module" "$entry" failed || true
    return 1
}

function exec_entries {
    local module
    module="$(_module_resolve "$1")" || return 1
    local seen
    for seen in "${_module_exec_stack[@]}"; do
        if [[ $seen == "$module" ]]; then
            echo "Dependency cycle detected at module: $module" >&2
            return 1
        fi
    done
    _module_exec_stack+=("$module")
    local list entry file kind rawfile rawname sub
    local -i rc=0
    list="$(_module_entry_list "$module")"
    while IFS= read -r rawfile; do
        rawname=${rawfile##*/}
        case $rawname in '_'*|'.'*|'README.md') continue ;; esac
        _module_entry_kind "$rawname" >/dev/null || echo "module $module: ignoring unknown file $rawname" >&2
    done < <(find "$ALATAR_MODULES_HOME/$module" -maxdepth 1 -type f | sort)
    local -a order=(deps repos packages vars files xdgdirs mimeapps sysunits units userunits tidy)
    for kind in "${order[@]}"; do
        ((rc == 0)) || break
        while IFS=$'\t' read -r entry file; do
            [[ $entry == "$kind" ]] || continue
            _module_exec_entry "$module" "$entry" "$file" || { rc=1; break; }
        done <<< "$list"
    done
    if ((rc == 0)); then
        while IFS= read -r sub; do
            exec_entries "$sub" || { rc=1; break; }
        done < <(_module_submodules "$module")
    fi
    unset '_module_exec_stack[-1]'
    return $rc
}

# Run a module: dependencies first, then its own subtasks.
# Subtasks whose status is done are skipped.
#
# Usage: alatar module run <name>
function module_run_subcommand {
    _one_arg "module run" "$@" || return
    local module
    module="$(_module_resolve "$1")" || return 1
    exec_entries "$module" || return 1
    if _has_fn _units_start_session; then
        _units_start_session || return 1
    fi
}

# Show the status of a module and each of its subtasks.
#
# Usage: alatar module status <name>
#
# Prints "<entry>: <status>" per subtask, then "<name>: <status>".
# Exits 0 only when the module status is done.
function module_status_subcommand {
    _one_arg "module status" "$@" || return
    local module=$1
    _require_module "$module" || return 1
    local list entry file st
    local -i rc=0
    list="$(_module_entry_list "$module")"
    while IFS=$'\t' read -r entry file; do
        [[ -n $entry ]] || continue
        printf '%s: %s\n' "$entry" "$(_module_entry_status "$module" "$entry" "$file")"
    done <<< "$list"
    st="$(module_status "$module" 2>/dev/null)" || rc=$?
    printf '%s: %s\n' "$module" "$st"
    return $rc
}

# List and manage modules.
#
# Usage: alatar module <command> [arguments]
function module_command {
    sub_dispatcher "module" "$@"
}