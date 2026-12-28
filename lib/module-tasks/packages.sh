if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/module-tasks/packages.sh: source this file, do not execute it" >&2
    exit 1
fi

function _packages_binary_probe {
    local dest
    dest="$(_expand_path "${_pkg_prefix[$1]}" "$HOME")"
    [[ -x $dest/bin/${_pkg_name[$1]} ]] || return 1
    if [[ -n ${_pkg_version[$1]} ]]; then
        "$dest/bin/${_pkg_name[$1]}" --version 2>/dev/null | grep -qF "${_pkg_version[$1]}"
    fi
}

function _packages_probe {
    case ${_pkg_source[$1]} in
        flatpak) flatpak info "${_pkg_name[$1]}" >/dev/null 2>&1 ;;
        binary) _packages_binary_probe "$1" ;;
        *)
            pacman -Q -- "${_pkg_name[$1]}" >/dev/null 2>&1 || return 1
            if pacman -Qk -- "${_pkg_name[$1]}" 2>&1 | grep -q 'could not open file'; then
                return 2
            fi
            ;;
    esac
}

function _packages_load {
    _kv_records_load "$1" _pkg
    local -a _keep=()
    local -i i before
    for ((i = 0; i < _pkg_count; i++)); do
        [[ -n ${_pkg_name[i]} ]] || continue
        if [[ -z ${_pkg_source[i]} ]]; then
            echo "module packages: record for '${_pkg_name[i]}' missing source" >&2
            return 1
        fi
        before=0
        case ${_pkg_before[i]} in 1|true) before=1 ;; esac
        _pkg_before[i]=$before
        _keep+=("$i")
    done
    local field
    local -a _vals=()
    for field in name source before url sha256 prefix version nodeps early assume; do
        _vals=()
        for i in "${_keep[@]}"; do
            local -n _arr=_pkg_${field}
            _vals+=("${_arr[i]}")
        done
        local -n _dst=_pkg_${field}
        _dst=("${_vals[@]}")
    done
    _pkg_count=${#_keep[@]}
}

function module_exec_packages {
    local file=$1 name dir dest tmpdir archive top entry
    local -a pacman_pkgs=() aur_boot=() pakku_pkgs=() flatpak_pkgs=() binary_idx=() built=() entries=() pacman_re=() pakku_re=() assume_args=()
    local -i i
    _pacman_unlock
    _packages_load "$file" || return 1
    for ((i = 0; i < _pkg_count; i++)); do
        _packages_probe "$i"
        local -i prc=$?
        if ((prc == 0)); then continue; fi
        if ((prc == 2)); then
            case ${_pkg_source[i]} in
                arch) pacman_re+=("${_pkg_name[i]}") ;;
                *) pakku_re+=("${_pkg_name[i]}") ;;
            esac
            continue
        fi
        case ${_pkg_source[i]} in
            flatpak) flatpak_pkgs+=("${_pkg_name[i]}") ;;
            binary) binary_idx+=("$i") ;;
            aur)
                if ((_pkg_before[i])) || [[ ${_pkg_nodeps[i]} == 1 || ${_pkg_early[i]} == 1 ]]; then aur_boot+=("$i"); else pakku_pkgs+=("${_pkg_name[i]}"); fi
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
    # Sync+upgrade first when anything pacman-based is pending: a stale
    # local database references package versions the mirrors have already
    # dropped (404s), and installing against it would be a partial upgrade.
    if ((${#pacman_pkgs[@]} || ${#pacman_re[@]} || ${#pakku_pkgs[@]} || ${#pakku_re[@]} || ${#aur_boot[@]})); then
        _sudo pacman -Syu --noprogress --noconfirm < <(yes) || return 1
    fi
    if ((${#pacman_pkgs[@]})); then
        _sudo pacman -S --needed --noprogress --noconfirm -- "${pacman_pkgs[@]}" < <(yes) || return 1
    fi
    for name in "${pacman_re[@]}"; do
        if ! _sudo pacman -S --noprogress --noconfirm -- "$name" < <(yes); then
            _sudo pacman -R --noconfirm "$name" </dev/null >/dev/null 2>&1 || true
            _sudo rm -rf -- /var/lib/pacman/local/"$name"-*
            _sudo pacman -S --overwrite '*' --noprogress --noconfirm -- "$name" < <(yes) || return 1
        fi
    done
    for i in "${aur_boot[@]}"; do
        name=${_pkg_name[i]}
        dir="$(mktemp -d "/var/tmp/alatar-aur-${name}.XXXXXX")" || return 1
        git clone --depth 1 "https://aur.archlinux.org/${name}.git" "$dir/repo" </dev/null || { rm -rf -- "$dir"; return 1; }
        if [[ ${_pkg_nodeps[i]} == 1 ]]; then
            (cd "$dir/repo" && yes | TMPDIR=/var/tmp makepkg --nodeps --noconfirm) || { rm -rf -- "$dir"; return 1; }
        else
            (cd "$dir/repo" && yes | TMPDIR=/var/tmp makepkg -sc --noconfirm) || { rm -rf -- "$dir"; return 1; }
        fi
        mapfile -t built < <(find "$dir/repo" -maxdepth 1 -type f -name '*.pkg.tar.*' ! -name '*.sig' | sort)
        if ((${#built[@]} == 0)); then
            echo "module packages: makepkg produced no package for $name" >&2
            rm -rf -- "$dir"
            return 1
        fi
        if [[ ${_pkg_nodeps[i]} == 1 ]]; then
            _sudo pacman -U --nodeps --noprogress --noconfirm -- "${built[@]}" < <(yes) || { rm -rf -- "$dir"; return 1; }
        else
            _sudo pacman -U --noprogress --noconfirm -- "${built[@]}" < <(yes) || { rm -rf -- "$dir"; return 1; }
        fi
        rm -rf -- "$dir"
    done
    local -a _assumes=()
    local _one_assume
    local -i _ai
    for ((_ai = 0; _ai < _pkg_count; _ai++)); do
        [[ -n ${_pkg_assume[_ai]} ]] || continue
        IFS=',' read -ra _assumes <<< "${_pkg_assume[_ai]}"
        for _one_assume in "${_assumes[@]}"; do
            assume_args+=(--assume-installed "$_one_assume")
        done
    done
    if ((${#pakku_pkgs[@]} || ${#pakku_re[@]})); then
        local pakku_conf="$HOME/.config/pakku/pakku.conf"
        if ! grep -q '^TmpDir' "$pakku_conf" 2>/dev/null; then
            mkdir -p "$(dirname -- "$pakku_conf")" /var/tmp/pakku-arch
            if [[ -f $pakku_conf ]] && grep -q '^\[options\]' "$pakku_conf"; then
                sed -i '/^\[options\]/a TmpDir = \/var\/tmp\/pakku-arch' "$pakku_conf"
            else
                printf '%s\n' '[options]' 'TmpDir = /var/tmp/pakku-arch' >> "$pakku_conf"
            fi
        fi
    fi
    if ((${#pakku_pkgs[@]})); then
        command -v pakku >/dev/null 2>&1 || { echo "module packages: pakku not found" >&2; return 1; }
        TMPDIR=/var/tmp pakku -S --needed --noconfirm "${assume_args[@]}" -- "${pakku_pkgs[@]}" < <(yes) || return 1
    fi
    if ((${#pakku_re[@]})); then
        TMPDIR=/var/tmp pakku -S --noconfirm "${assume_args[@]}" -- "${pakku_re[@]}" < <(yes) || return 1
    fi
    for i in "${binary_idx[@]}"; do
        if [[ -z ${_pkg_url[i]} || -z ${_pkg_prefix[i]} ]]; then
            echo "module packages: binary record for '${_pkg_name[i]}' missing url or prefix" >&2
            return 1
        fi
        dest="$(_expand_path "${_pkg_prefix[i]}" "$HOME")"
        tmpdir="$(mktemp -d)" || return 1
        archive="$tmpdir/pkg.tar.xz"
        curl -fsSL -o "$archive" "${_pkg_url[i]}" </dev/null || { rm -rf -- "$tmpdir"; return 1; }
        if [[ -n ${_pkg_sha256[i]} ]]; then
            printf '%s  %s\n' "${_pkg_sha256[i]}" "$archive" | sha256sum -c - >/dev/null || {
                echo "module packages: sha256 mismatch for ${_pkg_name[i]}" >&2
                rm -rf -- "$tmpdir"
                return 1
            }
        fi
        mkdir -p "$tmpdir/extract"
        tar -xJf "$archive" -C "$tmpdir/extract" || { rm -rf -- "$tmpdir"; return 1; }
        mapfile -t entries < <(find "$tmpdir/extract" -mindepth 1 -maxdepth 1)
        mkdir -p "$(dirname -- "$dest")"
        rm -rf -- "$dest"
        if ((${#entries[@]} == 1)) && [[ -d ${entries[0]} ]]; then
            mv -- "${entries[0]}" "$dest"
        else
            mkdir -p -- "$dest"
            cp -a -- "$tmpdir/extract/." "$dest/"
        fi
        rm -rf -- "$tmpdir"
        mkdir -p "$HOME/.local/bin"
        for entry in "$dest/bin"/*; do
            [[ -f $entry && -x $entry ]] || continue
            ln -sfn -- "$entry" "$HOME/.local/bin/${entry##*/}" || return 1
        done
        _packages_probe "$i" || {
            echo "module packages: binary install of ${_pkg_name[i]} failed probe" >&2
            return 1
        }
    done
    if ((${#flatpak_pkgs[@]})); then
        _sudo flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo < <(yes) || return 1
        _sudo flatpak install -y flathub "${flatpak_pkgs[@]}" < <(yes) || return 1
    fi
}

function module_status_packages {
    _packages_load "$1" || { printf '%s\n' failed; return 1; }
    local -i i
    for ((i = 0; i < _pkg_count; i++)); do
        if ! _packages_probe "$i"; then
            printf '%s\n' pending
            return 1
        fi
    done
    printf '%s\n' done
}