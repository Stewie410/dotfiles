#!/usr/bin/env bash
# @name require.fn
# @brief Require item(s) are `$SHELL` functions

# @description Validate if name is a `$SHELL` function
# @arg $1 string Name
# @exitcode 0 Name is a `$SHELL` function
# @exitcode 1 Name is not a `$SHELL` function
require.fn() {
	local -a result
	mapfile -t result < <(command -V "${1}")
	[[ "${result[0]}" == *" function" ]] \
		&& return 0
	return 1
}

# @description Validate if any arguments are `$SHELL` functions
# @arg $@ string Name
# @exitcode 0 At least one name is a `$SHELL` function
# @exitcode 1 No names are `$SHELL` functions
require.fn.any() {
	while (($# > 0)); do
		require.fn "${1}" \
			&& return 0
		shift
	done
	return 1
}

# @description Validate if all arguments are `$SHELL` functions
# @arg $@ string Name
# @exitcode 0 All names are `$SHELL` functions
# @exitcode 1 At least 1 name is not a `$SHELL` function
require.fn.all() {
	while (($# > 0)); do
		require.fn "${1}" \
			|| return 1
		shift
	done
	return 0
}

# @description Validate exactly 1 argument is a `$SHELL` function
# @arg $@ string Name
# @exitcode 0 Exactly 1 name is a `$SHELL` function
# @exitcode 1 No names are `$SHELL` functions
# @exitcode 2 More than 1 name are `$SHELL` functions
require.fn.one() {
	local found
	while (($# > 0)); do
		require.fn "${1}" \
			&& ((found++))
		shift
	done
	case "${found:-0}" in
	0) return 1 ;;
	1) return 0 ;;
	*) return 2 ;;
	esac
}
