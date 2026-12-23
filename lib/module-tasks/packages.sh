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
    _kv_records_load "$1" _pkg
    local -a _names=() _sources=() _befores=()
    local -i i before
    for ((i = 0; i < _pkg_count; i++)); do
        [[ -n ${_pkg_name[i]} ]] || continue
        if [[ -z ${_pkg_source[i]} ]]; then
            echo "module packages: record for '${_pkg_name[i]}' missing source" >&2
            return 1
        fi
        before=0
        case ${_pkg_before[i]} in 1|true) before=1 ;; esac
        _names+=("${_pkg_name[i]}")
        _sources+=("${_pkg_source[i]}")
        _befores+=("$before")
    done
    _pkg_name=("${_names[@]}")
    _pkg_source=("${_sources[@]}")
    _pkg_before=("${_befores[@]}")
    _pkg_count=${#_names[@]}
}

function module_exec_packages {
    local file=$1 name dir
    local -a pacman_pkgs=() aur_boot=() pakku_pkgs=() flatpak_pkgs=() built=()
    local -i i
    _packages_load "$file" || return 1
    for ((i = 0; i < _pkg_count; i++)); do
        _packages_probe "${_pkg_name[i]}" "${_pkg_source[i]}" && continue
        case ${_pkg_source[i]} in
            flatpak) flatpak_pkgs+=("${_pkg_name[i]}") ;;
            aur)
                if ((_pkg_before[i])); then aur_boot+=("${_pkg_name[i]}"); else pakku_pkgs+=("${_pkg_name[i]}"); fi
                ;;
            arch)
                if ((_pkg_before[i])); then pacman_pkgs+=("${_pkg_name[i]}"); else pakku_pkgs+=("${_pkg_name[i]}"); fi
                ;;
            *)
                echo "module packages: unknown source '${_pkg_source[i]}' for '${_pkg_name[i]}'" >&2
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
    if ((${#pakku_pkgs[@]})); then
        command -v pakku >/dev/null 2>&1 || { echo "module packages: pakku not found" >&2; return 1; }
        pakku -S --needed --noconfirm --assume-installed scenefx0.5 --assume-installed mopidy=4.0.0 -- "${pakku_pkgs[@]}" || return 1
    fi
    if ((${#flatpak_pkgs[@]})); then
        _sudo flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo || return 1
        _sudo flatpak install -y flathub "${flatpak_pkgs[@]}" || return 1
    fi
}

function module_status_packages {
    _packages_load "$1" || { printf '%s\n' failed; return 1; }
    local -i i
    for ((i = 0; i < _pkg_count; i++)); do
        if ! _packages_probe "${_pkg_name[i]}" "${_pkg_source[i]}"; then
            printf '%s\n' pending
            return 1
        fi
    done
    printf '%s\n' done
}