if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/module-tasks/units.sh: source this file, do not execute it" >&2
    exit 1
fi

_session_units=()
_session_restart=()

function _unit_kind {
    case $1 in
        *.service) printf '%s\n' service ;;
        *.timer) printf '%s\n' timer ;;
        *.target) printf '%s\n' target ;;
        *.path) printf '%s\n' path ;;
        *) return 1 ;;
    esac
}

function _unit_session_bound {
    [[ $1 == *-session.target ]] && return 0
    grep -Eq '^(Wants|Requires|Requisite|BindsTo|PartOf|Upholds|Before|After|Conflicts|OnFailure|OnSuccess|PropagatesStopTo|StopPropagatedFrom|WantedBy|RequiredBy|UpheldBy)=.*-session\.target' "$2"
}

function _unit_oneshot {
    grep -Eq '^[ \t]*Type=oneshot' "$1"
}

function _session_live {
    command -v systemctl >/dev/null 2>&1 || return 1
    local display="" runtime="" key val
    while IFS='=' read -r key val; do
        case $key in
            WAYLAND_DISPLAY) display=$val ;;
            XDG_RUNTIME_DIR) runtime=$val ;;
        esac
    done < <(systemctl --user show-environment 2>/dev/null)
    [[ -n $display ]] || return 1
    [[ -n $runtime ]] || runtime=/run/user/$UID
    [[ -S $runtime/$display ]]
}

function _units_start_session {
    ((${#_session_units[@]} || ${#_session_restart[@]})) || return 0
    _session_live || return 0
    local u
    for u in "${_session_units[@]}"; do
        [[ $u == *.target ]] || continue
        systemctl --user --no-block start "$u" || return 1
    done
    for u in "${_session_units[@]}"; do
        [[ $u == *.target ]] && continue
        systemctl --user --no-block start "$u" || return 1
    done
    for u in "${_session_restart[@]}"; do
        systemctl --user restart "$u" || return 1
    done
}

function module_exec_units {
    local file=$1 name=${1##*/} kind
    local destdir="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
    local dest=$destdir/$name
    kind="$(_unit_kind "$name")" || return 1
    mkdir -p -- "$destdir" || return 1
    if [[ ! -f $dest ]] || ! cmp -s -- "$file" "$dest"; then
        if [[ $kind != target ]] && systemctl --user is-active --quiet "$name" 2>/dev/null; then
            if _unit_session_bound "$name" "$file"; then
                _session_restart+=("$name")
            else
                echo "alatar: $name unit file changed - restart it to apply"
            fi
        fi
        cp -- "$file" "$dest" || return 1
        systemctl --user daemon-reload || return 1
    fi
    if _unit_session_bound "$name" "$file"; then
        if [[ $kind != target ]]; then
            systemctl --user enable "$name" || return 1
        fi
        _session_units+=("$name")
    elif [[ $kind == target ]]; then
        systemctl --user start "$name" || return 1
    else
        systemctl --user enable --now "$name" || return 1
    fi
}

function module_status_units {
    local file=$1 name=${1##*/} enabled
    local dest="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/$name"
    if [[ ! -f $dest ]] || ! cmp -s -- "$file" "$dest"; then
        printf '%s\n' pending
        return 1
    fi
    enabled="$(systemctl --user is-enabled "$name" 2>/dev/null)"
    case $enabled in
        enabled|enabled-runtime|static|alias) ;;
        *)
            printf '%s\n' pending
            return 1
            ;;
    esac
    if _unit_session_bound "$name" "$file" && ! _session_live; then
        printf '%s\n' done
        return 0
    fi
    if _unit_oneshot "$file"; then
        printf '%s\n' done
        return 0
    fi
    if [[ $(systemctl --user is-active "$name" 2>/dev/null) == active ]]; then
        printf '%s\n' done
    else
        printf '%s\n' pending
        return 1
    fi
}