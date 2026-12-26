#!/usr/bin/env bash
# @name require.cmd
# @brief Require names are executables in `$PATH`

# @description Validate if name is an executable in `$PATH`
# @arg $1 string Name
# @exitcode 0 Name is an executable in `$PATH`
# @exitcode 1 Name is not in `$PATH` and/or not an executable
require.cmd() {
	local -a result
	mapfile -t result < <(command -V "${1}")
	[[ "${result[0]}" == *" is /"* && -x "/${result[0]#*/}" ]] \
		&& return 0
	return 1
}

# @description Validate at least 1 name is an executable in `$PATH`
# @arg $@ string Name
# @exitcode 0 At least 1 name is an executable in `$PATH`
# @exitcode 1 No names are executables in `$PATH`
require.cmd.any() {
	while (($# > 0)); do
		require.cmd "${1}" \
			&& return 0
		shift
	done
	return 1
}

# @description Validate all names are executables in `$PATH`
# @arg $@ string Name
# @exitcode 0 All names are executables in `$PATH`
# @exitcode 1 At least one name is not an executable in `$PATH`
require.cmd.all() {
	while (($# > 0)); do
		require.cmd "${1}" \
			|| return 1
		shift
	done
	return 0
}

# @description Validate exactly 1 name is an executable in `$PATH`
# @arg $@ string Name
# @exitcode 0 Exactly 1 name is an executable in `$PATH`
# @exitcode 1 No names are executables in `$PATH`
# @exitcode 2 Multiple names are executables in `$PATH`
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
