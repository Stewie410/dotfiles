#!/usr/bin/env bash
# @name libarray.join
# @brief Concatenate array(s) into a string

# @description Concat arguments by given delimeter
# @arg $1 string Delimiter
# @arg $@ any[] Array element(s)
# @stdout String
array.join() {
    local i str
    str="${2}"
    if (($# > 2)); then
        for i in "${@:3}"; do
            str+="${1}${i}"
        done
    fi
    printf '%s\n' "${str}"
}
