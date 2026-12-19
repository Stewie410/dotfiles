#!/usr/bin/env bash
# @name libarray.contains
# @brief Check if array contains a matching element
# @description
#   Check if array element(s) contain a match:
#       - String comparison
#       - Bash-Regex
#       - Glob

# @description Check if any element matches exact value
# @arg $1 string Value to compare
# @arg $@ any[] Array elements
# @exitcode 0 Found match
# @exitcode 1 No match
array.contains() {
    local search
    for search in "${@:2}"; do
        [[ "${search}" == "${1}" ]] && return 0
    done
    return 1
}

# @description Check if any elemnt matches regex
# @arg $1 string Bash-Regex
# @arg $@ any[] Array elements
# @exitcode 0 Found match
# @exitcode 1 No match
array.contains.regex() {
    local search
    for search in "${@:2}"; do
        [[ "${search}" =~ ${1} ]] && return 0
    done
    return 1
}

# @description Check if any element matches glob pattern
# @arg $1 string Glob
# @arg $@ any[] Array elements
# @exitcode 0 Found match
# @exitcode 1 No match
array.contains.glob() {
    local search
    for search in "${@:2}"; do
        # shellcheck disable=SC2053
        [[ "${search}" == ${1} ]] && return 0
    done
    return 1
}
