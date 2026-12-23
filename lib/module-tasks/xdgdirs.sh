if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/module-tasks/xdgdirs.sh: source this file, do not execute it" >&2
    exit 1
fi

function module_exec_xdgdirs {
    command -v xdg-user-dirs-update >/dev/null 2>&1 || {
        echo "module xdgdirs: xdg-user-dirs-update not found" >&2
        return 1
    }
    xdg-user-dirs-update
}

function module_status_xdgdirs {
    local file="${XDG_CONFIG_HOME:-$HOME/.config}/user-dirs.dirs" key val
    if [[ ! -f $file ]]; then
        printf '%s\n' pending
        return 1
    fi
    while IFS='=' read -r key val; do
        case $key in
            XDG_DESKTOP_DIR|XDG_DOWNLOAD_DIR|XDG_TEMPLATES_DIR|XDG_PUBLICSHARE_DIR|XDG_DOCUMENTS_DIR|XDG_MUSIC_DIR|XDG_PICTURES_DIR|XDG_VIDEOS_DIR)
                val=${val#[\"\']}
                val=${val%[\"\']}
                val="$(_expand_path "$val" "$HOME")"
                if [[ $val == "$HOME" || $val == "$HOME/" ]]; then continue; fi
                if [[ ! -d $val ]]; then
                    printf '%s\n' pending
                    return 1
                fi
                ;;
        esac
    done < "$file"
    printf '%s\n' done
}