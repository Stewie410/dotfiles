#!/usr/bin/env bash
# @name libarray.fill
# @brief Set all elements on an array to given value

# @description Set all elements of an array to a static value
# @arg $1 any Value
# @arg $2 string Array name
array.fill() {
    local -n arr="${2}"
    local i
    for i in "${!arr[@]}"; do
        arr["${i}"]="${1}"
    done
}

# @description Set elements in range to a static value
# @arg $1 any Value
# @arg $2 string Array name
# @arg $3 integer Range start
# @arg $4 integer? Range end if provided, defaults to end of array
array.fill.slice() {
    # shellcheck disable=SC2178
    local -n arr="${2}"
    local i
    for ((i = ${3}; i < ${4:-${#arr[@]}}; i++)); do
        arr["${i}"]="${1}"
    done
}
