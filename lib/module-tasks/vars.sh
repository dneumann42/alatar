if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/module-tasks/vars.sh: source this file, do not execute it" >&2
    exit 1
fi

function _vars_load {
    _var_names=()
    _var_prompts=()
    _var_defaults=()
    local file=$1 key value name="" prompt="" def=""
    while IFS= read -r line || [[ -n $line ]]; do
        key=${line%%$'\t'*}
        value=${line#*$'\t'}
        case $key in
            '')
                if [[ -n $name ]]; then
                    _var_names+=("$name")
                    _var_prompts+=("$prompt")
                    _var_defaults+=("$def")
                    name=""
                    prompt=""
                    def=""
                fi
                ;;
            name) name=$value ;;
            prompt) prompt=$value ;;
            default) def=$value ;;
        esac
    done < <(_kv_parse "$file"; printf '\n')
}

function _vars_file {
    printf '%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}/environment.d/50-alatar-vars.conf"
}

function _vars_file_value {
    local name=$1 file line
    file="$(_vars_file)"
    [[ -f $file ]] || return 1
    line="$(grep -E "^${name}=" "$file" | head -1)"
    [[ -n $line ]] || return 1
    line=${line#*=}
    line=${line#[\'\"]}
    line=${line%[\'\"]}
    printf '%s\n' "$line"
}

function _vars_store {
    local name=$1 value=$2 file tmp
    file="$(_vars_file)"
    mkdir -p -- "$(dirname -- "$file")" || return 1
    tmp="$(mktemp)" || return 1
    if [[ -f $file ]]; then
        grep -v -E "^${name}=" "$file" > "$tmp" || true
    fi
    printf '%s="%s"\n' "$name" "$value" >> "$tmp"
    mv -- "$tmp" "$file"
}

function module_exec_vars {
    _vars_load "$1" || return 1
    local -i i
    local name value source
    for ((i = 0; i < ${#_var_names[@]}; i++)); do
        name=${_var_names[i]}
        [[ -n ${!name:-} ]] && continue
        value=""
        source=""
        if value="$(_vars_file_value "$name")"; then
            source=file
        elif [[ -t 0 ]]; then
            read -r -p "${_var_prompts[i]}: " value </dev/tty || value=""
            [[ -n $value ]] || value=${_var_defaults[i]}
            source=prompt
        else
            value=${_var_defaults[i]}
            source=default
        fi
        if [[ -z $value ]]; then
            echo "module vars: $name is not set and no default or terminal available" >&2
            return 1
        fi
        export "$name=$value"
        if [[ $source != file ]]; then
            _vars_store "$name" "$value" || return 1
        fi
    done
}

function module_status_vars {
    _vars_load "$1" || { printf '%s\n' failed; return 1; }
    local -i i
    for ((i = 0; i < ${#_var_names[@]}; i++)); do
        if [[ -n ${!_var_names[i]:-} ]]; then continue; fi
        if _vars_file_value "${_var_names[i]}" >/dev/null; then continue; fi
        printf '%s\n' pending
        return 1
    done
    printf '%s\n' done
}