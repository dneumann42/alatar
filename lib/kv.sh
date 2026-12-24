if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo "lib/kv.sh: source this file, do not execute it" >&2
    exit 1
fi

function _kv_items {
    local raw=$1 item="" pending="" q="" c tab=$'\t'
    local -i i started=0
    for ((i = 0; i < ${#raw}; i++)); do
        c=${raw:i:1}
        if [[ -n $q ]]; then
            if [[ $c == "$q" ]]; then
                q=""
                started=1
            elif [[ $q == '"' && $c == '\' ]]; then
                i=$((i + 1))
                ((i < ${#raw})) && item+=${raw:i:1}
                started=1
            else
                item+=$c
                started=1
            fi
            continue
        fi
        case $c in
            '"'|"'")
                q=$c
                item+=$pending
                pending=""
                started=1
                ;;
            '\')
                i=$((i + 1))
                item+=$pending
                pending=""
                ((i < ${#raw})) && item+=${raw:i:1}
                started=1
                ;;
            ',')
                printf '%s\n' "$item"
                item=""
                pending=""
                started=0
                ;;
            ' '|"$tab")
                ((started)) && pending+=$c
                ;;
            *)
                item+=$pending
                pending=""
                started=1
                item+=$c
                ;;
        esac
    done
    printf '%s\n' "$item"
}

function _kv_line_parts {
    local line=$1 item tab=$'\t'
    _kv_key=""
    _kv_values=()
    while [[ $line == ' '* || $line == "$tab"* ]]; do line=${line:1}; done
    case $line in
        ''|'#'*) return 1 ;;
    esac
    case $line in
        *=*)
            _kv_key=${line%%=*}
            line=${line#*=}
            ;;
    esac
    while [[ $_kv_key == *' ' || $_kv_key == *"$tab" ]]; do _kv_key=${_kv_key%?}; done
    while IFS= read -r item; do
        _kv_values+=("$item")
    done < <(_kv_items "$line")
}

function _kv_entry {
    local item
    _kv_line_parts "$1" || return 0
    for item in "${_kv_values[@]}"; do
        printf '%s\t%s\n' "$_kv_key" "$item"
    done
}

function _kv_commands {
    local file=$1
    shift
    local -A required=() optional=()
    local spec name rest req opt key
    local -a keys=()
    for spec in "$@"; do
        name=${spec%%:*}
        req=""
        opt=""
        case $spec in
            *:*)
                rest=${spec#*:}
                IFS=',' read -ra keys <<< "$rest"
                for key in "${keys[@]}"; do
                    case $key in
                        *'?') opt+="${opt:+,}${key%?}" ;;
                        *) req+="${req:+,}$key" ;;
                    esac
                done
                ;;
        esac
        required[$name]=$req
        optional[$name]=$opt
    done
    local -a lines=()
    mapfile -t lines < <(_kv_effective_lines "$file")
    local -i i=0 idx
    local cmd pairkey is_req have
    local -a primary=() pairvals=() allkeys=() allreq=()
    while ((i < ${#lines[@]})); do
        _kv_line_parts "${lines[i]}" || { i=$((i + 1)); continue; }
        cmd=$_kv_key
        if ! [[ -v required[$cmd] ]]; then
            echo "kv: unknown command '$cmd'" >&2
            return 1
        fi
        primary=("${_kv_values[@]}")
        allkeys=()
        allreq=()
        if [[ -n ${required[$cmd]} ]]; then
            IFS=',' read -ra keys <<< "${required[$cmd]}"
            for key in "${keys[@]}"; do allkeys+=("$key"); allreq+=(1); done
        fi
        if [[ -n ${optional[$cmd]} ]]; then
            IFS=',' read -ra keys <<< "${optional[$cmd]}"
            for key in "${keys[@]}"; do allkeys+=("$key"); allreq+=(0); done
        fi
        pairvals=()
        for idx in "${!allkeys[@]}"; do
            pairkey=${allkeys[idx]}
            is_req=${allreq[idx]}
            have=0
            if ((i + 1 < ${#lines[@]})) && _kv_line_parts "${lines[i + 1]}" && [[ $_kv_key == "$pairkey" ]]; then
                have=1
                pairvals+=("${_kv_values[0]}")
                i=$((i + 1))
            elif ((is_req)); then
                echo "kv: command '$cmd' requires a following '$pairkey'" >&2
                return 1
            else
                pairvals+=("")
            fi
        done
        local v pv
        for v in "${primary[@]}"; do
            printf '%s' "$cmd"
            printf '\t%s' "$v"
            for pv in "${pairvals[@]}"; do printf '\t%s' "$pv"; done
            printf '\n'
        done
        i=$((i + 1))
    done
}
function _kv_expand_with {
    local str=$1
    local -n _vars=$2
    local out="" c name
    local -i i j
    for ((i = 0; i < ${#str}; i++)); do
        c=${str:i:1}
        if [[ $c == '\' && ${str:i+1:1} == '$' ]]; then
            out+='$'
            i=$((i + 1))
            continue
        fi
        if [[ $c == '$' ]]; then
            name=""
            j=$((i + 1))
            if [[ ${str:j:1} == '{' ]]; then
                j=$((i + 2))
                while ((j < ${#str})) && [[ ${str:j:1} != '}' ]]; do
                    name+=${str:j:1}
                    j=$((j + 1))
                done
                if ((j < ${#str})); then
                    if [[ -n ${_vars[$name]+x} ]]; then
                        out+=${_vars[$name]}
                    else
                        out+='${'
                        out+=$name
                        out+='}'
                    fi
                    i=$j
                    continue
                fi
            else
                while ((j < ${#str})) && [[ ${str:j:1} == [A-Za-z0-9_] ]]; do
                    name+=${str:j:1}
                    j=$((j + 1))
                done
                if [[ -n $name ]]; then
                    if [[ -n ${_vars[$name]+x} ]]; then
                        out+=${_vars[$name]}
                    else
                        out+='$'
                        out+=$name
                    fi
                    i=$((j - 1))
                    continue
                fi
            fi
        fi
        out+=$c
    done
    printf '%s' "$out"
}

function _kv_effective_lines {
    local -A vars=()
    local -a lines=() kept=()
    local line name value
    mapfile -t lines < <(sed -E 's/^[ \t]+//; s/[ \t]+$//' "$1")
    for line in "${lines[@]}"; do
        case $line in
            '$'*'='*)
                name=${line%%=*}
                name=${name:1}
                case $name in
                    ''|*[!A-Za-z0-9_]*) ;;
                    *)
                        value=${line#*=}
                        vars[$name]="$(_kv_expand_with "$value" vars)"
                        continue
                        ;;
                esac
                ;;
        esac
        kept+=("$line")
    done
    for line in "${kept[@]}"; do
        printf '%s\n' "$(_kv_expand_with "$line" vars)"
    done
}

function _kv_parse {
    _kv_effective_lines "$1" | while IFS= read -r line || [[ -n $line ]]; do
        case $line in
            '') printf '\n' ;;
            '#'* ) ;;
            *) _kv_entry "$line" ;;
        esac
    done
}

function _kv_records_load {
    local file=$1 prefix=$2 bare=${3:-} key value line k
    local -A rec=() seen_keys=()
    local -a _keys=()
    local _stale
    while IFS= read -r _stale; do unset "$_stale"; done < <(compgen -v "${prefix}_")
    local -n _count=${prefix}_count
    _count=0
    function _kv_flush_record {
        ((${#rec[@]})) || return 0
        local k
        local -n arr
        for k in "${_keys[@]}"; do
            declare -n arr=${prefix}_${k}
            arr+=("${rec[$k]:-}")
        done
        rec=()
        _count=$((_count + 1))
    }
    while IFS= read -r line || [[ -n $line ]]; do
        key=${line%%$'\t'*}
        value=${line#*$'\t'}
        if [[ -z $line ]]; then
            _kv_flush_record
            continue
        fi
        if [[ -z $key && -n $bare ]]; then
            _kv_flush_record
            key=$bare
            if [[ -z ${seen_keys[$key]:-} ]]; then
                seen_keys[$key]=1
                _keys+=("$key")
                local -n arr=${prefix}_${key}
arr=()
                local -i j
                for ((j = 0; j < _count; j++)); do arr+=(""); done
            fi
            rec[$key]=$value
            _kv_flush_record
            continue
        fi
        if [[ -z ${seen_keys[$key]:-} ]]; then
            seen_keys[$key]=1
            _keys+=("$key")
            local -n arr=${prefix}_${key}
arr=()
            local -i j
            for ((j = 0; j < _count; j++)); do arr+=(""); done
        fi
        rec[$key]=$value
    done < <(_kv_parse "$file"; printf '\n')
}
