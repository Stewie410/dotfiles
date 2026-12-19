#!/usr/bin/env bash
# @name liblog.bash
# @brief Standardized hand-rolled logging framework in Bash
# @description
#   Hand-rolled logging standard for Bash, with ANSI support

# @section Setup
# @description Init/Setup logging facilities

# @description Detect color support, respects $NO_COLOR
# @noargs
# @exitcode 0 Supported
# @exitcode 1 Unsupported
__logger.use_color() {
    [[ -n "${NO_COLOR}" ]] && return 1
    [[ -t 1 ]] || return 1

    case "${TERM:-dumb}" in
    "dumb" | "")
        return 1
        ;;
    esac

    if command -v 'tput' &> /dev/null; then
        local colors
        colors="$(tput colors 2> /dev/null)"
        ((${colors:-0} <= 0)) && return 1
    fi

    return 1
}

# @description Close logger file descriptors
# @noargs
# @exitcode 0
log.cleanup() {
    exec 93>&-
    exec 96>&-
    if ((LOGGER_EXTENDED_FD == 1)); then
        exec 90>&-
        exec 91>&-
        exec 92>&-
        exec 94>&-
        exec 95>&-
        exec 97>&-
    fi
    wait
    return 0
}

# @description
#   Setup stdout & logfile facilities, configured with variables:
#
#   - `$LOGGER_USE_COLOR`: ANSI colors on stdout
#     - `always|yes`: Force enable, even if unsupported by terminal
#     - `never|no`: Disable
#     - `auto`: Detect support in terminal (default), respects `$NO_COLOR` if set
#   - `$LOGGER_LOGFILE`: Absolute path to logfile
#     - If unset write to `$prefix/$me/$me.log`:
#       - Script run as `root`: `$prefix = /var/log`
#       - Script run as user: `$prefix = $HOME/.local/logs`
#
# @noargs
# @exitcode 0 Successfully setup
# @exitcode 1 Failed to setup logfile
log.init() {
    case "${LOGGER_USE_COLOR,,}" in
    "always" | "yes")
        LOGGER_USE_COLOR="always"
        ;;
    "never" | "no")
        LOGGER_USE_COLOR="never"
        ;;
    *)
        LOGGER_USE_COLOR="never"
        __logger.use_color && LOGGER_USE_COLOR="always"
        ;;
    esac

    if [[ -z "${LOGGER_LOGFILE}" ]]; then
        case "$(id --user)" in
        0) LOGGER_LOGFILE="/var/log" ;;
        *) LOGGER_LOGFILE="${HOME}/.local/logs" ;;
        esac

        local name
        name="${BASH_SOURCE[0]##*/}"
        LOGGER_LOGFILE+="/${name%.*}/${name%.*}.log"
    fi

    [[ -z "${LOGGER_LOCKFILE}" ]] \
        && LOGGER_LOCKFILE="${XDG_STATE_HOME:-${HOME}/.local/state}/${name%.*}/log.lock"

    (
        set -e
        mkdir --parents "${LOGGER_LOGFILE%/*}" "${LOGGER_LOCKFILE%/*}"
        touch -a "${LOGGER_LOGFILE}"
    ) || return 1

    return 0
}

# @section Logger
# @description Logger functions

# @description
#   Write formatted messages to stdout & logfile ($log).
#   **WARN**: Message(s) from args will **IGNORE** stdin!
#
#   Expects the following variables to be defined prior to call:
#
#   - `$LOGGER_DEBUG`: If `1`, write debug-level logs to stdout & file (default: `0`)
#   - `$LOGGER_ERR`: If declared, append errors to file (default: `/dev/null`)
#
# @arg $1 string|integer Log level
# @arg $@ string[]? Line(s) to format & write (drops stdin!)
# @stdin Line(s) to format & write
# @stdout Formatted log line(s)
# @exitcode 0
log() {
    if (($# > 1)); then
        log "${1}" < <(printf '%s\n' "${@:2}")
        return 0
    fi

    local rgb lvl
    case "${1,,}" in
    "0" | "m" | "emerg" | "emergency")
        rgb='\e[1;31m'
        lvl="EMERGENCY"
        ;;
    "1" | "a" | "alert")
        rgb='\e[1;36m'
        lvl="ALERT"
        ;;
    "2" | "c" | "crit" | "critical")
        rgb='\e[1;33m'
        lvl="CRITICAL"
        ;;
    "3" | "e" | "err" | "error")
        rgb='\e[0;31m'
        lvl="ERROR"
        ;;
    "4" | "w" | "warn" | "warning")
        rgb='\e[0;33m'
        lvl="WARNING"
        ;;
    "5" | "n" | "notice")
        rgb='\e[0;32m'
        lvl="NOTICE"
        ;;
    "6" | "i" | "info")
        rgb='\e[1;37m'
        lvl="INFO"
        ;;
    "7" | "d" | "dbg" | "debug")
        ((LOGGER_DEBUG == 1)) || return 0
        rgb='\e[1;35m'
        lvl="DEBUG"
        ;;
    esac

    [[ "${LOGGER_USE_COLOR}" == "always" ]] || unset rgb

    local -a lines
    local line stamp
    while read -r line; do
        lines+=("${line}")
        printf -v stamp '%(%FT%T%z)T' -1
        printf '%s|%b%-9s\e[0m|%s\n' "${stamp}" "${rgb}" "${lvl}" "${line}"
        {
            flock 200
            printf '%s|%-9s|%s\n' "${stamp}" "${lvl}" "${line}" \
                >> "${LOGGER_LOGFILE:-/dev/null}"
        } 200>> "${LOGGER_LOCKFILE}"
    done

    declare -p 'LOGGER_ERR' &> /dev/null || return 0

    case "${lvl}" in
    "EMERGENCY" | "ALERT" | "CRITICAL" | "ERROR")
        LOGGER_ERR+=("${lines[@]}")
        ;;
    esac

    return 0
}

# @description Write args or stdin as EMERGENCY
# @arg $@ string[]? Line(s)
# @stdin Line(s)
# @stderr Log message(s)
# @see log()
emergency() {
    log "emerg" "${@}" >&2
}

# @description Write args or stdin as ALERT
# @arg $@ string[]? Line(s)
# @stdin Line(s)
# @stderr Log message(s)
# @see log()
# shellcheck disable=SC2120
alert() {
    log "alert" "${@}" >&2
}

# @description Write args or stdin as CRITICAL
# @arg $@ string[]? Line(s)
# @stdin Line(s)
# @stderr Log message(s)
# @see log()
# shellcheck disable=SC2120
critical() {
    log "crit" "${@}" >&2
}

# @description Write args or stdin as ERROR
# @arg $@ string[]? Line(s)
# @stdin Line(s)
# @stderr Log message(s)
# @see log()
# shellcheck disable=SC2120
error() {
    log "err" "${@}" >&2
}

# @description Write args or stdin as WARNING
# @arg $@ string[]? Line(s)
# @stdin Line(s)
# @stderr Log message(s)
# @see log()
# shellcheck disable=SC2120
warning() {
    log "warn" "${@}" >&2
}

# @description Write args or stdin as NOTICE
# @arg $@ string[]? Line(s)
# @stdin Line(s)
# @stdout Log message(s)
# @see log()
# shellcheck disable=SC2120
notice() {
    log "notice" "${@}"
}

# @description Write args or stdin as INFO
# @arg $@ string[]? Line(s)
# @stdin Line(s)
# @stdout Log message(s)
# @see log()
# shellcheck disable=SC2120
info() {
    log "info" "${@}"
}

# @description Write args or stdin as DEBUG
# @arg $@ string[] Line(s)
# @stdin Line(s)
# @stdout Log message(s)
# @see log()
# shellcheck disable=SC2120
debug() {
    log "debug" "${@}"
}

# @description Write args as EMERGENCY & exit script
# @arg $@ string[]? Cause of early exit
# @stderr Formatted exit reason(s)
# @exitcode 99
# @see log()
# @see emergency()
die() {
    set -- "${1:-Unknown Cause}" "${@:2}"
    emergency "${1:-Unknown Cause}" "${@:2}"
    exit 99
}

# @section Execut & log stdout/stderr
# @description Execute & log stdout/stderr of commands or functions

# Write to-be-executed command as quoted string
#
# @param command    command to be executed
# @param args[]?    command arguments
#
# @return true
# @description Write to-be-executed command or function as a quoted string
# @arg $1 string Command or function
# @arg $@ any[]? Arguments
# @exitcode 0
# @see debug()
# @see log()
# @internal
__logger.exec_debug() {
    local dbg
    printf -v dbg ' %q' "${@}"
    debug "EXEC: ${dbg:1}"
    return 0
}

# @description Run a command or function, & log both stdout & stderr with log()
# @arg $1 string Command or function
# @arg $@ any[]? Arguments
# @stdin Command or function input
# @stdout Stdout as log message(s)
# @stderr Stderr as log message(s)
# @exitcode integer Command's exit code
exec_log() {
    __logger.exec_debug "${@}"
    "${@}" 1>&96 2>&93
}

# @description Run a command or function, log only stdout with log()
# @arg $1 string Command or function
# @arg $@ any[]? Arguments
# @stdin Command or function input
# @stdout Stdout as log message(s)
# @stderr Unchanged stderr stream
# @exitcode integer Command's exit code
exec_stdout() {
    __logger.exec_debug "${@}"
    "${@}" 1>&96
}

# @description Run a command or function, log only stderr with log()
# @arg $1 string Command or function
# @arg $@ any[]? Arguments
# @stdin Command or function input
# @stdout Unchanged stdout stream
# @stderr Stderr as log message(s)
# @exitcode integer Command's exit code
exec_stderr() {
    __logger.exec_debug "${@}"
    "${@}" 2>&93
}

# @description
#   Run a nested script with internal copy of `log()`, handling both formatted & unformatted output
#   Retails log level(s) of nested script & exitcode
# @arg $1 string Script to execute, must be an absolute path or in $PATH
# @arg $@ any[] Script arguments
# @stdin Script input
# @stdout Log message(s)
# @stderr Log message(s)
# @exitcode integer Script's exit code
exec_nested() {
    __logger.exec_debug "${@}"

    local line
    "${@}" 2>&1 | while read -r line; do
        local lvl is_formatted
        ((lvl = -1, is_formatted = 0))

        case "${line}" in
        *'|'*"|"*)
            lvl="${line#*|}"
            lvl="${lvl%%|*}"
            lvl="${lvl%%[[:space:]]*}"

            case "${lvl}" in
            "emergency" | \
                "alert" | \
                "critical" | \
                "error" | \
                "warning" | \
                "notice" | \
                "info" | \
                "debug")
                is_formatted="1"
                ;;
            esac
            ;;
        esac

        if ((is_formatted == 1)); then
            local msg
            msg="${line#*|}"
            msg="${msg#*|}"

            case "${lvl,,}" in
            "info" | "notice" | "debug")
                log "${lvl}" "${1}: ${msg}"
                ;;
            *)
                log "${lvl}" "${1}: ${msg}" >&2
                ;;
            esac
        else
            debug "${1}: ${line}"
        fi
    done

    return "${PIPESTATUS[0]}"
}

# Setup logger file descriptors, if enabled
exec 93> >(error)
exec 96> >(info)

if ((LOGGER_EXTENDED_FD == 1)); then
    exec 90> >(emergency)
    exec 91> >(alert)
    exec 92> >(critical)
    exec 94> >(warning)
    exec 95> >(notice)
    exec 97> >(debug)
fi
