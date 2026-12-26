#!/usr/bin/env bash
# @name require.generic
# @brief Require item(s) exist in `$PATH` or `$SHELL`

# @description Require at least 1 item present in $PATH or shell environment
# @arg $@ string[] Item(s)
# @exitcode 0 At least 1 item found
# @exitcode 1 Not item(s) found
require.any() {
	command -v "${@}" &> /dev/null
}

# @description Require all item(s) present in $PATH or shell environment
# @arg $@ string[] Item(s)
# @exitcode 0 All item(s) found
# @exitcode 1 At least 1 item missing
require.all() {
	local -a found
	mapfile -t found < <(command -v "${@}")
	((${#found[@]} == $#)) || return 1
	return 0
}

# @description Require exactly 1 item present in $PATH or shell environment
# @arg $@ string[] Item(s)
# @exitcode 0 Exactly 1 item found
# @exticode 1 No item(s) found
# @exticode 2 More than one item found
require.one() {
	local -a found
	mapfile -t found < <(command -v "${@}")

	case "${#found[@]}" in
	0) return 1 ;;
	1) return 0 ;;
	*) return 2 ;;
	esac
}
