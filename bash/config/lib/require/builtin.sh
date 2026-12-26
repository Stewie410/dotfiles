#!/usr/bin/env bash
# @name require.builtin
# @brief Require item(s) are `$SHELL` builtins

# @description Validate if name is a `$SHELL` builtin
# @arg $1 string Name
# @exitcode 0 Name is a `$SHELL` builtin
# @exitcode 1 Name is not a `$SHELL` builtin
require.builtin() {
	local -a result
	mapfile -t result < <(command -V "${1}")
	[[ "${result[0]}" == *" builtin" ]] \
		&& return 0
	return 1
}

# @description Validate at least 1 name is a `$SHELL` builtin
# @arg $@ string Name
# @exitcode 0 At least 1 name is a `$SHELL` builtin
# @exitcode 1 No names are `$SHELL` builtins
require.builtin.any() {
	while (($# > 0)); do
		require.builtin "${1}" \
			&& return 0
		shift
	done
	return 1
}

# @description Validate all names are `$SHELL` builtins
# @arg $@ string Name
# @exitcode 0 All names are `$SHELL` builtins
# @exitcode 1 At least 1 name is not a `$SHELL` builtin
require.builtin.all() {
	while (($# > 0)); do
		require.builtin "${1}" \
			|| return 1
		shift
	done
	return 0
}

# @description Validate exactly 1 name is a `$SHELL` builtin
# @arg $@ string Name
# @exitcode 0 Exactly 1 name is a `$SHELL` builtin
# @exitcode 1 No names are `$SHELL` builtins
# @exitcode 2 Multiple names are `$SHELL` builtins
require.builtin.one() {
	local found
	while (($# > 0)); do
		require.builtin "${1}" \
			&& ((found++))
		shift
	done
	case "${found:-0}" in
	0) return 1 ;;
	1) return 0 ;;
	*) return 2 ;;
	esac
}
