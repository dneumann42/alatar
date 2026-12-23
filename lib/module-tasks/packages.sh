if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/module-tasks/packages.sh: source this file, do not execute it" >&2
    exit 1
fi

function _packages_probe {
    case $2 in
        flatpak) flatpak info "$1" >/dev/null 2>&1 ;;
        *) pacman -Q -- "$1" >/dev/null 2>&1 ;;
    esac
}

function _packages_load {
    _pkg_names=()
    _pkg_sources=()
    _pkg_befores=()
    local file=$1 key value name="" source="" before=0
    while IFS= read -r line || [[ -n $line ]]; do
        key=${line%%$'\t'*}
        value=${line#*$'\t'}
        case $key in
            '')
                if [[ -n $name ]]; then
                    if [[ -z $source ]]; then
                        echo "module packages: record for '$name' missing source" >&2
                        return 1
                    fi
                    _pkg_names+=("$name")
                    _pkg_sources+=("$source")
                    _pkg_befores+=("$before")
                    name=""
                    source=""
                    before=0
                fi
                ;;
            name) name=$value ;;
            source) source=$value ;;
            before)
                case $value in 1|true) before=1 ;; *) before=0 ;; esac
                ;;
        esac
    done < <(_kv_parse "$file"; printf '\n')
}

function module_exec_packages {
    local file=$1 name dir
    local -a pacman_pkgs=() aur_boot=() paru_pkgs=() flatpak_pkgs=() built=()
    local -i i
    _packages_load "$file" || return 1
    for ((i = 0; i < ${#_pkg_names[@]}; i++)); do
        _packages_probe "${_pkg_names[i]}" "${_pkg_sources[i]}" && continue
        case ${_pkg_sources[i]} in
            flatpak) flatpak_pkgs+=("${_pkg_names[i]}") ;;
            aur)
                if ((_pkg_befores[i])); then aur_boot+=("${_pkg_names[i]}"); else paru_pkgs+=("${_pkg_names[i]}"); fi
                ;;
            arch)
                if ((_pkg_befores[i])); then pacman_pkgs+=("${_pkg_names[i]}"); else paru_pkgs+=("${_pkg_names[i]}"); fi
                ;;
            *)
                echo "module packages: unknown source '${_pkg_sources[i]}' for '${_pkg_names[i]}'" >&2
                return 1
                ;;
        esac
    done
    if ((${#pacman_pkgs[@]})); then
        _sudo pacman -S --needed --noconfirm -- "${pacman_pkgs[@]}" || return 1
    fi
    for name in "${aur_boot[@]}"; do
        dir="$(mktemp -d "/tmp/alatar-aur-${name}.XXXXXX")" || return 1
        git clone --depth 1 "https://aur.archlinux.org/${name}.git" "$dir/repo" || { rm -rf -- "$dir"; return 1; }
        (cd "$dir/repo" && makepkg -sc --noconfirm) || { rm -rf -- "$dir"; return 1; }
        mapfile -t built < <(find "$dir/repo" -maxdepth 1 -type f -name '*.pkg.tar.*' ! -name '*.sig' | sort)
        if ((${#built[@]} == 0)); then
            echo "module packages: makepkg produced no package for $name" >&2
            rm -rf -- "$dir"
            return 1
        fi
        _sudo pacman -U --noconfirm -- "${built[@]}" || { rm -rf -- "$dir"; return 1; }
        rm -rf -- "$dir"
    done
    if ((${#paru_pkgs[@]})); then
        command -v paru >/dev/null 2>&1 || { echo "module packages: paru not found" >&2; return 1; }
        paru -S --needed --noconfirm --skipreview --noprovides --useask --assume-installed scenefx0.5 --assume-installed mopidy=4.0.0 -- "${paru_pkgs[@]}" || return 1
    fi
    if ((${#flatpak_pkgs[@]})); then
        _sudo flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo || return 1
        _sudo flatpak install -y flathub "${flatpak_pkgs[@]}" || return 1
    fi
}

function module_status_packages {
    _packages_load "$1" || { printf '%s\n' failed; return 1; }
    local -i i
    for ((i = 0; i < ${#_pkg_names[@]}; i++)); do
        if ! _packages_probe "${_pkg_names[i]}" "${_pkg_sources[i]}"; then
            printf '%s\n' pending
            return 1
        fi
    done
    printf '%s\n' done
}