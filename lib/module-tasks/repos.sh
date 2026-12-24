if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/module-tasks/repos.sh: source this file, do not execute it" >&2
    exit 1
fi

function _repos_load {
    _kv_records_load "$1" _repo name
}

function _repo_section_index {
    local want=$1 mode=$2 i target low
    target="[${want,,}]"
    for ((i = 0; i < ${#_repo_conf_lines[@]}; i++)); do
        _trim_spaces "${_repo_conf_lines[i]}"
        low=${_trimmed,,}
        case $mode in
            active) [[ $low == "$target"* ]] && { printf '%s\n' "$i"; return 0; } ;;
            any) [[ $low == "$target"* || $low == "#$target"* ]] && { printf '%s\n' "$i"; return 0; } ;;
        esac
    done
    return 1
}

function _repo_directive_key {
    local t=$1 tab=$'\t'
    t=${t%%=*}
    t=${t// /}
    t=${t//$tab/}
    _repo_key=${t,,}
}

function _repo_enabled {
    local name=$1 h i commented
    h="$(_repo_section_index "$name" active)" || return 1
    for ((i = h + 1; i < ${#_repo_conf_lines[@]}; i++)); do
        _trim_spaces "${_repo_conf_lines[i]}"
        case $_trimmed in '['*|'#['*) break ;; esac
        commented=0
        if [[ $_trimmed == '#'* ]]; then
            commented=1
            _trim_spaces "${_trimmed:1}"
        fi
        _repo_directive_key "$_trimmed"
        if ((commented == 0)) && { [[ $_repo_key == include || $_repo_key == server ]]; }; then
            return 0
        fi
    done
    return 1
}

function _repo_enable {
    local name=$1 include=${2:-/etc/pacman.d/mirrorlist} server=$3
    local h i commented mirrors=0 mirror
    local -i last
    _repo_enabled "$name" && return 0
    if h="$(_repo_section_index "$name" any)"; then
        _trim_spaces "${_repo_conf_lines[h]}"
        if [[ $_trimmed == '#'* ]]; then
            _repo_conf_lines[h]=${_repo_conf_lines[h]/\#}
            _repo_changed=1
        fi
        for ((i = h + 1; i < ${#_repo_conf_lines[@]}; i++)); do
            _trim_spaces "${_repo_conf_lines[i]}"
            case $_trimmed in '['*|'#['*) break ;; esac
            commented=0
            if [[ $_trimmed == '#'* ]]; then
                commented=1
                _trim_spaces "${_trimmed:1}"
            fi
            _repo_directive_key "$_trimmed"
            if [[ $_repo_key == include || $_repo_key == server ]]; then
                if ((commented)); then
                    _repo_conf_lines[i]=${_repo_conf_lines[i]/\#}
                    _repo_changed=1
                fi
                mirrors=1
                break
            fi
        done
        if ((mirrors == 0)); then
            mirror="Include = $include"
            [[ -n $server ]] && mirror="Server = $server"
            _repo_conf_lines=("${_repo_conf_lines[@]:0:$((h + 1))}" "$mirror" "${_repo_conf_lines[@]:$((h + 1))}")
            _repo_changed=1
        fi
    else
        last=${#_repo_conf_lines[@]}
        _trim_spaces "${_repo_conf_lines[last - 1]:-}"
        if ((last > 0)) && [[ -n $_trimmed ]]; then
            _repo_conf_lines+=("")
        fi
        _repo_conf_lines+=("[$name]")
        if [[ -n $server ]]; then
            _repo_conf_lines+=("Server = $server")
        else
            _repo_conf_lines+=("Include = $include")
        fi
        _repo_changed=1
    fi
}

function module_exec_repos {
    local file=$1 conf=${ALATAR_PACMAN_CONF:-/etc/pacman.conf}
    local -i i changed_before
    local -a added=()
    local name tmp=""
    _pacman_unlock
    _repos_load "$file" || return 1
    ((_repo_count)) || return 0
    if [[ ! -f $conf ]]; then
        echo "module repos: missing pacman configuration: $conf" >&2
        return 1
    fi
    for ((i = 0; i < _repo_count; i++)); do
        if ! _valid_name "${_repo_name[i]}"; then
            echo "module repos: invalid repository name '${_repo_name[i]}'" >&2
            return 1
        fi
    done
    mapfile -t _repo_conf_lines < "$conf"
    _repo_changed=0
    for ((i = 0; i < _repo_count; i++)); do
        changed_before=$_repo_changed
        _repo_enable "${_repo_name[i]}" "${_repo_include[i]}" "${_repo_server[i]}" || return 1
        ((_repo_changed > changed_before)) && added+=("${_repo_name[i]}")
    done
    ((_repo_changed)) || return 0
    if [[ ! -f $conf.alatar ]]; then
        if [[ -w $conf ]]; then
            cp -- "$conf" "$conf.alatar" || return 1
        else
            _sudo cp -- "$conf" "$conf.alatar" || return 1
        fi
    fi
    if [[ -w $conf ]]; then
        printf '%s\n' "${_repo_conf_lines[@]}" > "$conf" || return 1
    else
        tmp="$(mktemp)" || return 1
        printf '%s\n' "${_repo_conf_lines[@]}" > "$tmp" || { rm -f -- "$tmp"; return 1; }
        _sudo cp -- "$tmp" "$conf" || { rm -f -- "$tmp"; return 1; }
        rm -f -- "$tmp"
    fi
    echo "alatar: enabled pacman repo(s): ${added[*]}"
    if [[ $conf == /etc/pacman.conf ]]; then
        _sudo pacman -Sy --noconfirm < <(yes) || {
            echo "module repos: enabled ${added[*]} in $conf, but the database refresh failed (run 'sudo pacman -Sy' yourself)" >&2
            return 1
        }
    fi
}

function module_status_repos {
    local conf=${ALATAR_PACMAN_CONF:-/etc/pacman.conf} name
    _repos_load "$1" || { printf '%s\n' failed; return 1; }
    if [[ ! -f $conf ]]; then
        echo "module repos: missing pacman configuration: $conf" >&2
        printf '%s\n' failed
        return 1
    fi
    mapfile -t _repo_conf_lines < "$conf"
    local -i i
    for ((i = 0; i < _repo_count; i++)); do
        if ! _repo_enabled "${_repo_name[i]}"; then
            printf '%s\n' pending
            return 1
        fi
    done
    printf '%s\n' done
}