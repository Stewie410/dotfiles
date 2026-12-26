#!/usr/bin/env bash
# @name require.cmd
# @brief Require item(s) are executables in `$PATH`

# @description Validate if arg is an executable in $PATH
# @arg $1 string Executable name
# @exitcode 0 Item is an executable in $PATH
# @exitcode 1 Item is not an executable or not in $PATH
require.cmd() {
	local -a result
	mapfile -t result < <(command -V "${1}")
	[[ "${result[0]}" == *" is /"* && -x "/${result[0]#*/}" ]] \
		&& return 0
	return 1
}

# @description Validate at least 1 argument is an executable in $PATH
# @arg $@ string Executable name
# @exitcode 0 At least 1 executable found
# @exitcode 1 No executables found
require.cmd.any() {
	while (($# > 0)); do
		require.cmd "${1}" \
			&& return 0
		shift
	done
	return 1
}

# @description Validate all arguments are executables in $PATH
# @arg $@ string Executable name
# @exitcode 0 All executables found
# @exitcode 1 At least 1 executable not found
require.cmd.all() {
	while (($# > 0)); do
		require.cmd "${1}" \
			|| return 1
		shift
	done
	return 0
}

# @description Validate exactly 1 argument is an executable in $PATH
# @arg $@ string Executable name
# @exitcode 0 Exactly 1 executable found
# @exitcode 1 No executables found
# @exitcode 2 More than 1 executable found
require.cmd.one() {
	local found
	while (($# > 0)); do
		require.cmd "${1}" \
			&& ((found++))
		shift
	done
	case "${found:-0}" in
	0) return 1 ;;
	1) return 0 ;;
	*) return 2 ;;
	esac
}
