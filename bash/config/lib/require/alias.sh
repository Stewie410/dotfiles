#!/usr/bin/env bash
# @name require.alias
# @brief Validate arguments are `$SHELL` aliases

# @description Validate if arg is a `$SHELL` alias
# @arg $1 string Alias name
# @exitcode 0 Item is an alias
# @exitcode 1 Item is not an alias
require.alias() {
	local -a result
	mapfile -t result < <(command -V "${1}")
	[[ "${result[0]}" == *" aliased "* ]] \
		&& return 0
	return 1
}

# @description Validate at least 1 argument is a `$SHELL` alias
# @arg $@ string Alias name
# @exitcode 0 At least 1 alias found
# @exitcode 1 No aliases found
require.alias.any() {
	while (($# > 0)); do
		require.alias "${1}" \
			&& return 0
		shift
	done
	return 1
}

# @description Validate all arguments are `$SHELL` aliases
# @arg $@ string Alias name
# @exitcode 0 All aliases found
# @exitcode 1 At least 1 alias not found
require.alias.all() {
	while (($# > 0)); do
		require.alias "${1}" \
			|| return 1
		shift
	done
	return 0
}

# @description Validate exactly 1 argument is a `$SHELL` alias
# @arg $@ string Names
# @exitcode 0 Exactly 1 argument is a `$SHELL` alias
# @exitcode 1 No arguments are `$SHELL` aliases
# @exitcode 2 More than 1 argument is a `$SHELL` alias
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
