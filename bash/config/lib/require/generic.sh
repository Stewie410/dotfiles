#!/usr/bin/env bash
# @name require.generic
# @brief Require names exist in `$PATH` or `$SHELL`

# @description Validate at least 1 name found in `$PATH` or `$SHELL`
# @arg $@ string Name
# @exitcode 0 At least 1 name found in `$PATH` or `$SHELL`
# @exitcode 1 No names found in `$PATH` or `$SHELL`
require.any() {
	command -v "${@}" &> /dev/null
}

# @description Validate all names found in `$PATH` or `$SHELL`
# @arg $@ string Name
# @exitcode 0 All names found in `$PATH` or `$SHELL`
# @exitcode 1 At least 1 name not found in `$PATH` or `$SHELL`
require.all() {
	local -a found
	mapfile -t found < <(command -v "${@}")
	((${#found[@]} == $#)) || return 1
	return 0
}

# @description Validate exactly 1 name found in `$PATH` or `$SHELL`
# @arg $@ string Name
# @exitcode 0 Exactly 1 name found in `$PATH` or `$SHELL`
# @exitcode 1 No names found in `$PATH` or `$SHELL`
# @exitcode 2 Multiple names found in `$PATH` or `$SHELL`
require.one() {
	local -a found
	mapfile -t found < <(command -v "${@}")
	case "${#found[@]}" in
	0) return 1 ;;
	1) return 0 ;;
	*) return 2 ;;
	esac
}
