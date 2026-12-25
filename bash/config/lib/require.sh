#!/usr/bin/env bash
# shellcheck disable=SC2329
# @name librequire
# @brief Validate named items appear in $PATH, shell environment or both
# @description
# 	Validate named items exist in:
# 		- $PATH
# 		- Shell environment (functions, aliases, etc.)
# 		- $PATH or shell environment

# @section Require Generic
# @description Require item(s) in $PATH or shell environment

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

# @section Require Executable
# @description Require executable(s) in $PATH

# @description Validate if arg is an executable in $PATH
# @arg $1 string Item to check
# @exitcode 0 Item is an executable in $PATH
# @exitcode 1 Item is not an executable or not in $PATH
# @internal
__require.is_exec() {
	local -a result
	mapfile -t result < <(command -V "${1}")
	[[ "${result[0]}" == *" is /"* && -x "${result[0]##* is }" ]] \
		&& return 0
	return 1
}

# @description Require at least 1 executable in $PATH
# @arg $@ string[] Executable(s)
# @exitcode 0 At least 1 executable found
# @exitcode 1 No executable(s) found
require.exec.any() {
	while (($# > 0)); do
		__require.is_exec "${1}" \
			&& return 0
		shift
	done
	return 1
}

# @description Require all executables in $PATH
# @arg $@ string[] Executable(s)
# @exitcode 0 All executable(s) found
# @exitcode 1 At least 1 executable missing
require.exec.all() {
	local total
	total="$#"

	local -a found
	while (($# > 0)); do
		__require.is_exec "${1}" \
			&& found+=("1")
		shift
	done

	((${#found[@]} == total)) \
		&& return 0

	return 1
}

# @description Require exactly 1 executable present in $PATH
# @arg $@ string[] Execuable(s)
# @exitcode 0 Exactly 1 executable found
# @exticode 1 No executables found
# @exticode 2 More than 1 executable found
require.exec.one() {
	local -a found

	while (($# > 0)); do
		__require.is_exec "${1}" \
			&& found+=("1")
		shift
	done

	case "${#found[@]}" in
	0) return 1 ;;
	1) return 0 ;;
	*) return 2 ;;
	esac
}

# @section Require Alias
# @description Require shell-aliases in shell environment

# @description Validate if arg is a shell alias
# @arg $1 string Item to check
# @exitcode 0 Item is a shell alias
# @exitcode 1 Item is not a shell alias
# @internal
__require.is_alias() {
	local -a result
	mapfile -t result < <(command -V "${1}")
	[[ "${result[0]}" == *" aliased "* ]] \
		&& return 0
	return 1
}

# @description Require at least 1 shell-alias in shell environment
# @arg $@ string[] Alias(es)
# @exitcode 0 At least 1 alias found
# @exitcode 1 No alias(es) found
require.alias.any() {
	while (($# > 0)); do
		__require.is_alias "${1}" \
			&& return 0
		shift
	done
	return 1
}

# @description Require all shell-aliases in shell environment
# @arg $@ string[] Aliase(s)
# @exitcode 0 All aliases found
# @exitcode 1 At least 1 alias missing
require.alias.all() {
	local total
	total="$#"

	local -a found
	while (($# > 0)); do
		__require.is_alias "${1}" \
			&& found+=("1")
		shift
	done

	((${#found[@]} == total)) \
		&& return 0

	return 1
}

# @description Require exactly 1 shell alias
# @arg $@ string[] Alias(es)
# @exitcode 0 Exactly 1 alias found
# @exitcode 1 No aliases found
# @exitcode 2 More than 1 alias found
require.alias.one() {
	local -a found

	while (($# > 0)); do
		__require.is_alias "${1}" \
			&& found+=("1")
		shift
	done

	case "${#found[@]}" in
	0) return 1 ;;
	1) return 0 ;;
	*) return 2 ;;
	esac
}

# @section Require Function
# @description Require shell-functions in shell environment

# @description Require at least 1 shell-function in shell environment
# @arg $@ string[] Function(s)
# @exitcode 0 At least 1 function found
# @exitcode 1 No function(s) found
require.func.any() {
	while (($# > 0)); do
		declare -F "${1}" > /dev/null \
			&& return 0
		shift
	done
	return 1
}

# @description Require all shell-function(s) in shell environment
# @arg $@ string[] Function(s)
# @exitcode 0 All functions found
# @exitcode 1 At least 1 function missing
require.func.all() {
	local total
	total="$#"

	local -a found
	while (($# > 0)); do
		declare -F "${1}" > /dev/null \
			&& found+=("1")
		shift
	done

	((${#found[@]} == total)) \
		&& return 0

	return 1
}

# @description Require exactly 1 shell function
# @arg $@ string[] Function(s)
# @exitcode 0 Exactly 1 function found
# @exitcode 1 No functions found
# @exitcode 2 More than 1 function found
require.func.one() {
	local -a found
	while (($# > 0)); do
		declare -F "${1}" > /dev/null \
			&& found+=("1")
		shift
	done

	case "${#found[@]}" in
	0) return 1 ;;
	1) return 0 ;;
	*) return 2 ;;
	esac
}

# @section Require Builtin
# @description Require shell-builtins in shell environment

# @description Validate if arg is a shell builtin
# @arg $1 string Item to check
# @exitcode 0 Item is a shell builtin
# @exitcode 1 Item is not a shell builtin
# @internal
__require.is_builtin() {
	local -a result
	mapfile -t result < <(command -V "${1}")
	[[ "${result[0]}" == *" builtin" ]] \
		&& return 0
	return 1
}

# @description Require at least 1 shell-builtin(s) in shell environment
# @arg $@ string[] Builtin(s)
# @exitcode 0 At least 1 builtin found
# @exitcode 1 No builtin(s) found
require.builtin.any() {
	while (($# > 0)); do
		__require.is_builtin "${1}" \
			&& return 0
		shift
	done
	return 1
}

# @description Require all shell-builtin(s) in shell environment
# @arg $@ string[] Builtin(s)
# @exitcode 0 All builtin(s) found
# @exitcode 1 At least one builtin missing
require.builtin.all() {
	local total
	total="$#"

	local -a found
	while (($# > 0)); do
		__require.is_builtin "${1}" \
			&& found+=("1")
		shift
	done

	((${#found[@]} == total)) \
		&& return 0

	return 1
}

# @description Require exactly 1 shell builtin
# @arg $@ string[] Builtin(s)
# @exitcode 0 Exactly 1 builtin found
# @exitcode 1 No builtins found
# @exitcode 2 More than 1 builtin found
require.func.one() {
	local -a found
	while (($# > 0)); do
		__require.is_builtin "${1}" \
			&& found+=("1")
		shift
	done

	case "${#found[@]}" in
	0) return 1 ;;
	1) return 0 ;;
	*) return 2 ;;
	esac
}
