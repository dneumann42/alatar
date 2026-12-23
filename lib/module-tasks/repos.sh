if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/module-tasks/repos.sh: source this file, do not execute it" >&2
    exit 1
fi

function _repos_load {
    _repo_names=()
    _repo_includes=()
    _repo_servers=()
    local file=$1 key value name="" include="" server=""
    while IFS= read -r line || [[ -n $line ]]; do
        key=${line%%$'\t'*}
        value=${line#*$'\t'}
        case $key in
            '')
                if [[ -n $value && -z $name ]]; then
                    _repo_names+=("$value")
                    _repo_includes+=("")
                    _repo_servers+=("")
                elif [[ -n $name ]]; then
                    _repo_names+=("$name")
                    _repo_includes+=("$include")
                    _repo_servers+=("$server")
                    name=""
                    include=""
                    server=""
                fi
                ;;
            name) name=$value ;;
            include) include=$value ;;
            server) server=$value ;;
        esac
    done < <(_kv_parse "$file"; printf '\n')
}

function _repo_trimmed {
    local line=$1
    while [[ $line == ' '* ]]; do line=${line:1}; done
    while [[ $line == *' ' ]]; do line=${line%?}; done
    printf '%s\n' "$line"
}

function _repo_section_index {
    local want=$1 mode=$2 i t low target
    target="[${want,,}]"
    for ((i = 0; i < ${#_repo_conf_lines[@]}; i++)); do
        t="$(_repo_trimmed "${_repo_conf_lines[i]}")"
        low=${t,,}
        case $mode in
            active) [[ $low == "$target"* ]] && { printf '%s\n' "$i"; return 0; } ;;
            commented) [[ $low == "#$target"* ]] && { printf '%s\n' "$i"; return 0; } ;;
            any) [[ $low == "$target"* || $low == "#$target"* ]] && { printf '%s\n' "$i"; return 0; } ;;
        esac
    done
    return 1
}

function _repo_directive_key {
    local t=$1
    t=${t%%=*}
    printf '%s' "$t" | tr -d ' \t' | tr 'A-Z' 'a-z'
}

function _repo_enabled {
    local name=$1 h i t key commented
    h="$(_repo_section_index "$name" active)" || return 1
    for ((i = h + 1; i < ${#_repo_conf_lines[@]}; i++)); do
        t="$(_repo_trimmed "${_repo_conf_lines[i]}")"
        case $t in '['*|'#['*) break ;; esac
        commented=0
        if [[ $t == '#'* ]]; then commented=1; t=${t:1}; t="$(_repo_trimmed "$t")"; fi
        key="$(_repo_directive_key "$t")"
        if ((commented == 0)) && { [[ $key == include || $key == server ]]; }; then
            return 0
        fi
    done
    return 1
}

function _repo_enable {
    local name=$1 include=${2:-/etc/pacman.d/mirrorlist} server=$3
    local h i t key commented mirrors=0 mirror
    _repo_enabled "$name" && return 0
    if h="$(_repo_section_index "$name" any)"; then
        t="$(_repo_trimmed "${_repo_conf_lines[h]}")"
        if [[ $t == '#'* ]]; then
            _repo_conf_lines[h]=${_repo_conf_lines[h]/\#}
            _repo_changed=1
        fi
        for ((i = h + 1; i < ${#_repo_conf_lines[@]}; i++)); do
            t="$(_repo_trimmed "${_repo_conf_lines[i]}")"
            case $t in '['*|'#['*) break ;; esac
            commented=0
            if [[ $t == '#'* ]]; then commented=1; t=${t:1}; t="$(_repo_trimmed "$t")"; fi
            key="$(_repo_directive_key "$t")"
            if [[ $key == include || $key == server ]]; then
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
        local -i last=${#_repo_conf_lines[@]}
        if ((last > 0)) && [[ -n $(_repo_trimmed "${_repo_conf_lines[last - 1]}") ]]; then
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
    _repos_load "$file" || return 1
    ((${#_repo_names[@]})) || return 0
    if [[ ! -f $conf ]]; then
        echo "module repos: missing pacman configuration: $conf" >&2
        return 1
    fi
    for ((i = 0; i < ${#_repo_names[@]}; i++)); do
        name=${_repo_names[i]}
        case $name in
            ''|*[!A-Za-z0-9._+-]*)
                echo "module repos: invalid repository name '$name'" >&2
                return 1
                ;;
        esac
        if ((${#name} > 64)); then
            echo "module repos: invalid repository name '$name'" >&2
            return 1
        fi
    done
    mapfile -t _repo_conf_lines < "$conf"
    _repo_changed=0
    for ((i = 0; i < ${#_repo_names[@]}; i++)); do
        changed_before=$_repo_changed
        _repo_enable "${_repo_names[i]}" "${_repo_includes[i]}" "${_repo_servers[i]}" || return 1
        ((_repo_changed > changed_before)) && added+=("${_repo_names[i]}")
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
        _sudo pacman -Sy --noconfirm || {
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
    for name in "${_repo_names[@]}"; do
        if ! _repo_enabled "$name"; then
            printf '%s\n' pending
            return 1
        fi
    done
    printf '%s\n' done
}