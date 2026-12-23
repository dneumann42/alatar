if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/module-tasks/vars.sh: source this file, do not execute it" >&2
    exit 1
fi

function _vars_load {
    _kv_records_load "$1" _var
    local -a _names=() _prompts=() _defaults=()
    local -i i
    for ((i = 0; i < _var_count; i++)); do
        [[ -n ${_var_name[i]} ]] || continue
        _names+=("${_var_name[i]}")
        _prompts+=("${_var_prompt[i]}")
        _defaults+=("${_var_default[i]}")
    done
    _var_name=("${_names[@]}")
    _var_prompt=("${_prompts[@]}")
    _var_default=("${_defaults[@]}")
    _var_count=${#_names[@]}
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
    for ((i = 0; i < _var_count; i++)); do
        name=${_var_name[i]}
        [[ -n ${!name:-} ]] && continue
        value=""
        source=""
        if value="$(_vars_file_value "$name")"; then
            source=file
        elif [[ -t 0 ]]; then
            read -r -p "${_var_prompt[i]}: " value </dev/tty || value=""
            [[ -n $value ]] || value=${_var_default[i]}
            source=prompt
        else
            value=${_var_default[i]}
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
    for ((i = 0; i < _var_count; i++)); do
        if [[ -n ${!_var_name[i]:-} ]]; then continue; fi
        if _vars_file_value "${_var_name[i]}" >/dev/null; then continue; fi
        printf '%s\n' pending
        return 1
    done
    printf '%s\n' done
}