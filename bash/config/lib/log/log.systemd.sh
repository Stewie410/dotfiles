#!/usr/bin/env bash
# @name liblog.systemd
# @brief Standardized logging framework for scripts running as systemd services
# @description
#   Standardized logging framework for scripts running as systemd services
#
#   Systemd Unit must specify the following:
#
#   ```dosini
#   [Service]
#   StandardError=journal
#   StandardOutput=journal
#   LogLevelMax=debug
#   SyslogIdentifier=script_name
#   SyslogLevel=info
#   SyslogFacility=daemon
#   SyslogLevelPrefix=true
#   ```

# @section Cleanup
# @description Cleanup logging facilities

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

    local id
    case "${1,,}" in
    "0" | "m" | "emerg" | "emergency")
        id="0"
        ;;
    "1" | "a" | "alert")
        id="1"
        ;;
    "2" | "c" | "crit" | "critical")
        id="2"
        ;;
    "3" | "e" | "err" | "error")
        id="3"
        ;;
    "4" | "w" | "warn" | "warning")
        id="4"
        ;;
    "5" | "n" | "notice")
        id="5"
        ;;
    "6" | "i" | "info")
        id="6"
        ;;
    "7" | "d" | "dbg" | "debug")
        ((LOGGER_DEBUG == 1)) || return 0
        id="7"
        ;;
    esac

    local -a lines
    local line
    while read -r line; do
        lines+=("${line}")
        printf '<%d>%s\n' "${id}" "${line}" >&4
    done

    declare -p 'err' &> /dev/null \
        || return 0

    ((id <= 3)) && err+=("${lines[@]}")

    return 0
}

# @description Write args or stdin as EMERGENCY
# @arg $@ string[]? Line(s)
# @see log()
# shellcheck disable=SC2120
emergency() {
    log "emerg" "${@}"
}

# @description Write args or stdin as EMERGENCY
# @arg $@ string[]? Line(s)
# @see log()
# shellcheck disable=SC2120
alert() {
    log "alert" "${@}"
}

# @description Write args or stdin as EMERGENCY
# @arg $@ string[]? Line(s)
# @see log()
# shellcheck disable=SC2120
critical() {
    log "crit" "${@}"
}

# @description Write args or stdin as EMERGENCY
# @arg $@ string[]? Line(s)
# @see log()
# shellcheck disable=SC2120
error() {
    log "err" "${@}"
}

# @description Write args or stdin as EMERGENCY
# @arg $@ string[]? Line(s)
# @see log()
# shellcheck disable=SC2120
warning() {
    log "warn" "${@}"
}

# @description Write args or stdin as EMERGENCY
# @arg $@ string[]? Line(s)
# @see log()
# shellcheck disable=SC2120
notice() {
    log "notice" "${@}"
}

# @description Write args or stdin as EMERGENCY
# @arg $@ string[]? Line(s)
# @see log()
# shellcheck disable=SC2120
info() {
    log "info" "${@}"
}

# @description Write args or stdin as EMERGENCY
# @arg $@ string[]? Line(s)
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
