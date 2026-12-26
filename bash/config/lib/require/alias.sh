#!/usr/bin/env bash
# @name require.alias
# @brief Validate names are `$SHELL` aliases

# @description Validate if name is a `$SHELL` alias
# @arg $1 string Name
# @exitcode 0 Name is an alias
# @exitcode 1 Name is not an alias
require.alias() {
	local -a result
	mapfile -t result < <(command -V "${1}")
	[[ "${result[0]}" == *" aliased "* ]] \
		&& return 0
	return 1
}

# @description Validate at least 1 name is a `$SHELL` alias
# @arg $@ string Name
# @exitcode 0 At least 1 name is a `$SHELL` alias
# @exitcode 1 No names are `$SHELL` aliases
require.alias.any() {
	while (($# > 0)); do
		require.alias "${1}" \
			&& return 0
		shift
	done
	return 1
}

# @description Validate all names are `$SHELL` aliases
# @arg $@ string Name
# @exitcode 0 All names are `$SHELL` aliases
# @exitcode 1 At least 1 name is not a `$SHELL` alias
require.alias.all() {
	while (($# > 0)); do
		require.alias "${1}" \
			|| return 1
		shift
	done
	return 0
}

# @description Validate exactly 1 name is a `$SHELL` alias
# @arg $@ string Names
# @exitcode 0 Exactly 1 name is a `$SHELL` alias
# @exitcode 1 No names are `$SHELL` aliases
# @exitcode 2 Multiple names are `$SHELL` aliases
require.alias.one() {
	local found
	while (($# > 0)); do
		require.alias "${1}" \
			&& ((found++))
		shift
	done
	case "${found:-0}" in
	0) return 1 ;;
	1) return 0 ;;
	*) return 2 ;;
	esac
}
