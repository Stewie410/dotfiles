#!/usr/bin/env bash
# @name libarray.find
# @brief Locate element(s) in an indexed-array

# @section Index Of
# @description Find all indeces matching pattern

# @description Print all indeces of static value
# @arg $1 any Value
# @arg $@ any[] Array element(s)
# @stdout Matching indeces
array.index_of() {
    local i count
    for i in "${@:2}"; do
        [[ "${i}" == "${1}" ]] && printf '%d\n' "${count:=0}"
        ((count++))
    done
}

# @description Print all indeces matching regex
# @arg $1 Bash-Regex
# @arg $@ any[] Array element(s)
# @stdout Matching indeces
array.index_of.regex() {
    local i count
    for i in "${@:2}"; do
        [[ "${i}" =~ ${1} ]] && printf '%d\n' "${count:=0}"
        ((count++))
    done
}

# @description Print all indeces matching glob
# @arg $1 string Glob
# @arg $@ any[] Array element(s)
# @stdout Matching indeces
array.index_of.glob() {
    local i count
    for i in "${@:2}"; do
        # shellcheck disable=SC2053
        [[ "${i}" == ${1} ]] && printf '%d\n' "${count:=0}"
        ((count++))
    done
}

# @section First Index
# @description Find first index matching pattern

# @description Print first index matching static value
# @arg $1 any Value
# @arg $@ any[] Array element(s)
# @stdout First matched index
array.first_index_of() {
    local i count
    for i in "${@:2}"; do
        if [[ "${i}" == "${1}" ]]; then
            printf '%d\n' "${count:=0}"
            return
        fi
        ((count++))
    done
}

# @description Print first index matching regex
# @arg $1 string Bash-Regex
# @arg $@ any[] Array element(s)
# @stdout First matched index
array.first_index_of.regex() {
    local i count
    for i in "${@:2}"; do
        if [[ "${i}" =~ ${1} ]]; then
            printf '%d\n' "${count:=0}"
            return
        fi
        ((count++))
    done
}

# @description Print first index matching glob
# @arg $1 string Glob
# @arg $@ any[] Array element(s)
# @stdout First matched index
array.first_index_of.glob() {
    local i count
    for i in "${@:2}"; do
        # shellcheck disable=SC2053
        if [[ "${i}" == ${1} ]]; then
            printf '%d\n' "${count:=0}"
            return
        fi
        ((count++))
    done
}

# @section Last Index Of
# @description Find last index matching pattern

# @description Print last index matching static value
# @arg $1 any Value
# @arg $@ any[] Array element(s)
# @stdout Last matched index
array.last_index_of() {
    local i val
    val="${1}"
    shift

    for ((i = $# - 1; i >= 0; i--)); do
        if [[ "${*:i:1}" == "${val}" ]]; then
            printf '%d\n' "${i}"
            return
        fi
    done
}

# @description Print last index matching regex
# @arg $1 string Bash-Regex
# @arg $2 any[] Array element(s)
# @stdout Last matched index
array.last_index_of.regex() {
    local i rgx
    rgx="${1}"
    shift

    for ((i = $# - 1; i >= 0; i--)); do
        if [[ "${*:i:1}" =~ ${rgx} ]]; then
            printf '%d\n' "${i}"
            return
        fi
    done
}

# @description Print last index matching glob
# @arg $1 string Glob
# @arg $@ any[] Array element(s)
# @stdout Last matched index
array.last_index_of.glob() {
    local i pat
    pat="${1}"
    shift

    for ((i = $# - 1; i >= 0; i--)); do
        # shellcheck disable=SC2053
        if [[ "${*:i:1}" == ${pat} ]]; then
            printf '%d\n' "${i}"
            return
        fi
    done
}

# @section Find by Function
# @description
#   Find indeces by function/callback reference.
#   Function/callback reference should accept a single argument & return match result as an exitcode (true=0, false=1+)

# @description Print indeces that satisfy function reference
# @arg $1 string Function name
# @arg $@ any[] Array element(s)
# @stdout Indeces that satisfy function
array.find() {
    local i count
    for i in "${@:2}"; do
        (exec "${1}" "${i}") && printf '%d\n' "${count:=0}"
        ((count++))
    done
}

# @description Print first index that satifies function/callback reference
# @arg $1 string Function name
# @arg $@ any[] Array element(s)
# @stdout First index that satisfies function
array.find_first() {
    local i count
    for i in "${@:2}"; do
        if (exec "${1}" "${i}"); then
            printf '%d\n' "${count:=0}"
            return
        fi
        ((count++))
    done
}

# @description Print last index that satisfies function/callback reference
# @arg $1 string Function name
# @arg $@ any[] Array element(s)
# @stdout Last index that satisifies function
array.find_last() {
    local i fun
    fun="${1}"
    shift

    for ((i = $# - 1; i >= 0; i--)); do
        if (exec "${fun}" "${*:i:1}"); then
            printf '%d\n' "${i}"
            return
        fi
    done
}
