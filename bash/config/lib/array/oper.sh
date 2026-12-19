#!/usr/bin/env bash
# @name libarray.oper
# @brief Common indexed-array operations

# @description Reverse order of array
# @arg $1 string Array name
array.reverse() {
	local -n arr="${1}"
	local i

	((${#arr[@]} == 1)) && return
	shift
	for ((i = ${#arr[@]} - 1; i >= 0; i--)); do
		set -- "${@}" "${i}"
	done
	arr=("${@}")
}

# @description Remove & print last element of array
# @arg $1 string Array name
# @stdout Element
array.pop() {
	# shellcheck disable=SC2178
	local -n arr="${1}"
	printf '%s\n' "${arr[-1]}"
	unset 'arr[-1]'
}

# @description Remove & print first element of array
# @arg $1 string Array name
# @stdout Element
array.shift() {
	# shellcheck disable=SC2178
	local -n arr="${1}"
	printf '%s\n' "${arr[0]}"
	arr=("${arr[@]:1}")
}

# @description Insertion-Sort array elements, constracted to index if provided
# @arg $1 string Array name
# @arg $2 integer? Constrain sort to given index, defaults to array length
array.isort() {
	# shellcheck disable=SC2178
	local -n arr="${1}"
	(($# == 1)) \
		&& set -- "${1}" "${#arr[@]}"

	local i j k
	for ((i = 1; i < ${2}; i++)); do
		((j = 0))
		for ((k = i - 1; k >= 0; k--)); do
			((arr[k] > arr[i])) \
				&& ((j++))
		done

		local x y
		for ((x = i, y = i - 1; j > 0; x--, y--, j--)); do
			((arr[x] = arr[x] ^ arr[y]))
			((arr[y] = arr[x] ^ arr[y]))
			((arr[x] = arr[x] ^ arr[y]))
		done
	done
}
