#!/usr/bin/env bash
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
require.item() {
	command -v "${@}" &> /dev/null
}

# @description Require all item(s) present in $PATH or shell environment
# @arg $@ string[] Item(s)
# @exitcode 0 All item(s) found
# @exitcode 1 At least 1 item missing
require.item.all() {
	local -a list
	mapfile -t list < <(command -v "${@}")
	((${#list[@]} == $#)) || return 1
	return 0
}

# @section Require Executable
# @description Require executable(s) in $PATH

# @description Require at least 1 executable in $PATH
# @arg $@ string[] Executable(s)
# @exitcode 0 At least 1 executable found
# @exitcode 1 No executable(s) found
require.exec() {
	local item count
	while read -r item; do
		[[ "${item}" == *" is /"* && -x "${item##* is }" ]] && return 0
	done < <(command -v "${@}")
	return 1
}

# @description Require all executables in $PATH
# @arg $@ string[] Executable(s)
# @exitcode 0 All executable(s) found
# @exitcode 1 At least 1 executable missing
require.exec.all() {
	local item count
	count="$#"
	while (($# > 0)); do
		while read -r item; do
			[[ "${item}" == *" is /"* && -x "${item##* is }" ]] || return 1
			((count--))
			break
		done < <(command -V "${1}")
		shift
	done
	((count == 0)) || return 1
	return 0
}

# @section Require Alias
# @description Require shell-aliases in shell environment

# @description Require at least 1 shell-alias in shell environment
# @arg $@ string[] Alias(es)
# @exitcode 0 At least 1 alias found
# @exitcode 1 No alias(es) found
require.alias() {
	local item
	while read -r item; do
		[[ "${item}" == *"is aliased to"* ]] && return 0
	done < <(command -V "${@}")
	return 1
}

# @description Require all shell-aliases in shell environment
# @arg $@ string[] Aliase(s)
# @exitcode 0 All aliases found
# @exitcode 1 At least 1 alias missing
require.alias.all() {
	local item count
	count="$#"
	while (($# > 0)); do
		while read -r item; do
			[[ "${item}" == *"is aliased to"* ]] || return 1
			((count--))
			break
		done < <(command -V "${1}")
		shift
	done
	((count == 0)) || return 1
	return 0
}

# @section Require Function
# @description Require shell-functions in shell environment

# @description Require at least 1 shell-function in shell environment
# @arg $@ string[] Function(s)
# @exitcode 0 At least 1 function found
# @exitcode 1 No function(s) found
require.func() {
	local item
	while (($# > 0)); do
		while read -r item; do
			[[ "${item}" == "${1} is a function" ]] && return 0
			break
		done < <(command -V "${1}")
		shift
	done
	return 1
}

# @description Require all shell-function(s) in shell environment
# @arg $@ string[] Function(s)
# @exitcode 0 All functions found
# @exitcode 1 At least 1 function missing
require.func.all() {
	local item count
	count="$#"
	while (($# > 0)); do
		while read -r item; do
			[[ "${item}" == "${1} is a function" ]] || return 1
			((count--))
			break
		done < <(command -V "${1}")
		shift
	done
	((count == 0)) || return 1
	return 0
}

# @section Require Builtin
# @description Require shell-builtins in shell environment

# @description Require at least 1 shell-builtin(s) in shell environment
# @arg $@ string[] Builtin(s)
# @exitcode 0 At least 1 builtin found
# @exitcode 1 No builtin(s) found
require.builtin() {
	local item
	while (($# > 0)); do
		while read -r item; do
			[[ "${item}" == *"shell builtin" ]] && return 0
			break
		done < <(command -V "${1}")
		shift
	done
	return 1
}

# @description Require all shell-builtin(s) in shell environment
# @arg $@ string[] Builtin(s)
# @exitcode 0 All builtin(s) found
# @exitcode 1 At least one builtin missing
require.builtin.all() {
	local item count
	count="$#"
	while (($# > 0)); do
		while read -r item; do
			[[ "${item}" == *"shell builtin" ]] || return 1
			((count--))
			break
		done < <(command -V "${1}")
		shift
	done
	((count == 0)) || return 1
	return 0
}
