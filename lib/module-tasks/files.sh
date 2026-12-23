if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/module-tasks/files.sh: source this file, do not execute it" >&2
    exit 1
fi

function module_exec_files {
    local file=$1 module_dir cmd arg1 arg2 target src out
    module_dir="$(dirname -- "$file")"
    out="$(_kv_commands "$file" directory 'file:content?' 'link:to')" || return $?
    while IFS=$'\t' read -r cmd arg1 arg2; do
        [[ -n $cmd ]] || continue
        case $cmd in
            directory)
                target="$(_expand_path "$arg1" "$module_dir")"
                mkdir -p -- "$target" || return 1
                ;;
            file)
                target="$(_expand_path "$arg1" "$module_dir")"
                if [[ -e $target || -L $target ]]; then continue; fi
                mkdir -p -- "$(dirname -- "$target")" || return 1
                if [[ -n $arg2 ]]; then
                    printf '%s\n' "$arg2" > "$target" || return 1
                else
                    : > "$target" || return 1
                fi
                ;;
            link)
                src="$(_expand_path "$arg1" "$module_dir")"
                target="$(_expand_path "$arg2" "$module_dir")"
                if [[ -d $target && ! -L $target ]]; then
                    echo "module files: link destination is a directory: $target" >&2
                    return 1
                fi
                mkdir -p -- "$(dirname -- "$target")" || return 1
                ln -sfn -- "$src" "$target" || return 1
                ;;
        esac
    done <<< "$out"
}

function module_status_files { _module_status_marker "$@"; }