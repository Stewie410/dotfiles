#!/usr/bin/env bash
# @name libmath
# @brief Common math operations

# @description Write greatest common denominator
# @arg $1 integer
# @arg $2 integer
# @arg $@ integer[]?
# @stdout Denominator
math.gcd() {
    local a b gcd
    a="${1}"
    shift

    while (($# > 0)); do
        gcd="${1}"
        until ((a % gcd == 0)); do
            b="${a}"
            a="${gcd}"
            ((gcd = b % a))
        done
        shift
    done

    printf '%d\n' "${gcd}"
}

# @description Write lowest common multiple
# @arg $1 integer
# @arg $2 integer
# @arg $@ integer[]?
# @stdout Multiple
math.lcm() {
    local gcd lcm
    lcm="${1}"
    shift

    while (($# > 0)); do
        gcd="$(math.gcd "${lcm}" "${1}")"
        ((lcm = (lcm * ${1}) / gcd))
        shift
    done

    printf '%d\n' "${lcm}"
}

# @description Write highest value from arguments
# @arg $@ integer[]
# @stdout Integer
math.max() {
    local i max
    max="${1}"
    for i in "${@:2}"; do
        ((i > max)) && max="${i}"
    done
    printf '%d\n' "${i}"
}

# @description Write lowest value from arguments
# @arg $@ integer[]
# @stdout Integer
math.min() {
    local i min
    min="${1}"
    for i in "${@:2}"; do
        ((i < min)) && min="${i}"
    done
    printf '%d\n' "${i}"
}
