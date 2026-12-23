#!/usr/bin/env bash
# @name log.bash
# @brief Logging framework for bash-compatible shells
# @description
#   Standardized DIY logging framework for bash-compatible shells
#
#   The following variables are required to be set prior to sourcing:
#
#   - `$SCRIPT_NAME`: Basename of calling script (e.g. `foo.sh`)
#
#   Configuration handled through environment variables:
#
#   - `$LOG_FILE`: Absolute path to logfile
#   - `$LOG_NO_LOCK`: If "1", do not use lockfile when writing to `$LOG_FILE`
#   - `$LOG_DEBUG`: If "1", include debug-level logs in output
#   - `$LOG_ANSI`:
#     - `always`: Always use ANSI formatting for stdout/stderr
#     - `never`: Never use ANSI formatting for stdout/stderr
#     - `auto`: Detect if terminal supports ANSI formatting (default)
#   - `$NO_COLOR`: If not "0" or undefined, disable ANSI formatting when writing to stdout/stderr
#   - `$LOG_DAEMON`: Use `journald` log format
#     - Ignores `$LOG_FILE`, `$LOG_NO_LOCK`, & ANSI-related options
#
#   Additionally, the following internal environment variables are set as shared-state:
#
#   - `$__LOG_FD_PID`: Array of `exec ...` PIDs for stream redirection, see `exec_*()` functions
#   - `$__LOG_ERRLOG`: Absolute path to temporary errors file
#   - `$__LOG_LOCKFILE`: Absolute path to lockfile, if enabled

# @section Setup
# @description Initialize logging facilities

# @description
#   Determine if ANSI formatting is supported & should be used.
#   Responses `$NO_COLOR` if defined.
#
# @noargs
# @exitcode 0 ANSI formatting is supported
# @exitcode 1 ANSI formatting not supported or disabled
# @internal
__log.ansi() {
    # daemon/journald
    [[ "${LOG_DAEMON:-0}" == "1" ]] \
        && return 1

    [[ "${NO_COLOR:-0}" == "1" ]] \
        && return 1

    # stdin is a terminal
    [[ -t 1 ]] \
        || return 1

    [[ "${TERM:-dumb}" == "dumb" ]] \
        && return 1

    command -v 'tput' &> /dev/null \
        || return 1

    set -- "$(tput colors 2> /dev/null)"
    ((${1} <= 0)) \
        && return 1

    return 0
}

# @description Setup log/lock files & redirection
# @noargs
# @set LOG_ANSI If unset or 'auto', calls __log.ansi() to determine ANSI support
# @set LOG_FILE If unset, set user-accessible logfile path
# @set __LOG_ERRLOG Temporary file containing errors
# @set __LOG_LOCKFILE Logfile lock
# @set __LOG_FD_PID Array of stdout (fd98) & stderr (fd99) redirect PIDs
# @exitcode 0 Successfully setup
# @exitcode 1 Failed to create log/lock directory
# @exitcode 2 Failed to create logfile(s)
log.init() {
    if ((LOG_DAEMON == 1)); then
        unset LOG_FILE LOG_ANSI __LOG_LOCKFILE
    else
        if [[ "${LOG_ANSI}" == "auto" ]]; then
            LOG_ANSI="never"
            __log.ansi \
                && LOG_ANSI="always"
        fi

        if [[ -z "${LOG_FILE}" ]]; then
            case "$(id -u)" in
            0) LOG_FILE="/var/log" ;;
            *) LOG_FILE="${HOME}/.local/logs" ;;
            esac
            LOG_FILE+="/${SCRIPT_NAME%.*}/${SCRIPT_NAME%.*}.log"
        fi

        case "${LOG_FILE}" in
        "/dev/null"*)
            __LOG_ERRLOG="${HOME}/.local/state/${SCRIPT_NAME%.*}/${SCRIPT_NAME%.*}.err"
            mkdir -p "${__LOG_ERRLOG%/*}" 2> /dev/null \
                || return 1

            touch -a "${__LOG_ERRLOG}" 2> /dev/null \
                || return 2

            __LOG_LOCKFILE="${__LOG_ERRLOG%.*}.log.lock"
            mkdir -p "${__LOG_LOCKFILE%/*}" 2> /dev/null \
                || return 1
            ;;
        *)
            __LOG_ERRLOG="${LOG_FILE%.*}.err"
            __LOG_LOCKFILE="${LOG_FILE}.lock"

            mkdir -p "${LOG_FILE%/*}" 2> /dev/null \
                || return 1

            touch -a "${LOG_FILE}" "${__LOG_ERRLOG}" 2> /dev/null \
                || return 2
            ;;
        esac
    fi

    exec 98> >(log info)
    __LOG_FD_PID+=("$!")

    exec 99> >(log warn)
    __LOG_FD_PID+=("$!")

    return 0
}

# @section Log writers
# @description Log writers

# @description Traditional logging to stdout & logfile, intended to be called by log()
# @noargs
# @set lines Append unformatted line(s) to array, for error recording
# @see log()
# @interal
__log.logger() {
    __log.file() {
        printf '%s|%-9s|%s\n' "${@}" >> "${LOG_FILE:-/dev/null}"
    }

    if [[ -n "${__LOG_LOCKFILE}" && -d "${__LOG_LOCKFILE%/*}" ]]; then
        # shellcheck disable=SC2329
        __log.file() {
            flock 200
            printf '%s|%-9s|%s\n' "${@}" >> "${LOG_FILE:-/dev/null}"
        } 200>> "${__LOG_LOCKFILE}"
    fi

    local line stamp
    while IFS="" read -r line || [[ -n "${line}" ]]; do
        lines+=("${line}")
        printf -v stamp '%(%FT%T%z)T' -1

        # shellcheck disable=SC2154
        printf '%s|%b%-9s%b|%s\n' \
            "${stamp}" "${fmt}" "${name}" "${clear}" "${line}"

        # shellcheck disable=SC2154
        __log.file "${stamp}" "${name}" "${line}"
    done

    return 0
}

# If journald support requested, use journald-style logging
if ((LOG_DAEMON == 1)); then
    # @description Journald logging to stdout, intended to be called by log()
    # @noargs
    # @set lines Append unformatted line(s) to array, for error recording
    # @see log()
    # @interal
    __log.logger() {
        local line
        while IFS="" read -r line || [[ -n "${line}" ]]; do
            lines+=("${line}")
            printf '<%d>%s\n' "${lvl}" "${line}"
        done
    }
fi

# @description
#   Format & write log lines to stdout/stderr and optional logfile.
#
#   Acceptable levels:
#
#   - `0|emerg|emergency`
#   - `1|alert`
#   - `2|crit|critical`
#   - `3|err|error`
#   - `4|warn|warning`
#   - `5|notice`
#   - `6|info` (default)
#   - `7|debug`
#
#   **WARN**: Ignores `stdin` if messages passed in arguments!
#
# @arg $1 string? Log level (default: info)
# @arg $@ any[]? Messages to be written
# @stdin Messages to be written
# @stdout Non-error log messages
# @stderr Error log messages
# @exitcode 0
log() {
    if (($# > 1)); then
        log "${1}" < <(printf '%s\n' "${@:2}")
        return 0
    fi

    local fmt name lvl clear
    clear='\e[0m'
    case "${1,,}" in
    0 | "emerg" | "emergency")
        fmt='\e[1;31m'
        name="EMERGENCY"
        lvl="0"
        ;;
    1 | "alert")
        fmt='\e[1;36m'
        name="ALERT"
        lvl="1"
        ;;
    2 | "crit" | "critical")
        fmt='\e[1;33m'
        name="CRITICAL"
        lvl="2"
        ;;
    3 | "err" | "error")
        fmt='\e[0;31m'
        name="ERROR"
        lvl="3"
        ;;
    4 | "warn" | "warning")
        fmt='\[0;33m'
        name="WARNING"
        lvl="4"
        ;;
    5 | "notice")
        fmt='\e[0;32m'
        name="NOTICE"
        lvl="5"
        ;;
    7 | "debug")
        [[ "${LOG_DEBUG:-0}" == "1" ]] \
            || return 0
        fmt='\e[1;35m'
        name="DEBUG"
        lvl="7"
        ;;
    *)
        fmt='\e[1;37m'
        name="INFO"
        lvl="6"
        ;;
    esac

    [[ "${LOG_ANSI,,}" == "always" ]] \
        || unset fmt clear

    local -a lines
    case "${name}" in
    "EMERGENCY" | "ALERT" | "CRITICAL" | "ERROR")
        __log.logger >&2
        printf '%s\n' "${lines[@]}" >> "${__LOG_ERRLOG:-/dev/null}"
        ;;
    "WARNING" | "DEBUG")
        __log.logger >&2
        ;;
    "NOTICE" | "INFO")
        __log.logger
        ;;
    esac

    return 0
}

# @description Log args as emergency-level, then early-exit
# @arg $@ string[]? Cause for early exit, defaults to "Unknown Cause"
# @stderr Log message(s)
# @exitcode 1
# @see log()
log.die() {
    set -- "${1:-Unknown Cause}" "${@:2}"
    log emerg "${@}"
    exit 1
}

# @section Exec Logging
# @description Execute & log stdout/stderr streams

# @description Log a command & its arguments as debug-level
# @arg $1 string Command or Function
# @arg $@ any[]? Argument(s)
# @stderr Debug message, if enabled
# @exitcode 0
# @internal
__log.debug() {
    local dbg
    printf -v dbg ' %q' "${@}"
    log debug "EXEC: ${dbg:1}"
    return 0
}

# @description Run a command & stream stdout/stderr to log()
# @arg $@ any[]? Command/Function & arguments
# @stdin Depends on command
# @stdout Stream as info logs
# @stderr Stream as warning logs
# @exitcode integer Command exit-code
log.exec() {
    __log.debug "${@}"
    "${@}" 1>&98 2>&99
}

# @description Run a command & stream stdout to log()
# @arg $@ any[]? Command/Function & arguments
# @stdin Depends on command
# @stdout Stream as info logs
# @stderr Unchanged stderr stream
# @exitcode integer Command exit-code
log.exec_stdout() {
    __log.debug "${@}"
    "${@}" 1>&98
}

# @description Run a command & stream stderr to log()
# @arg $@ any[]? Command/Function & arguments
# @stdin Depends on command
# @stdout Unchanged stdout stream
# @stderr Stream as warning logs
# @exitcode integer Command exit-code
log.exec_stderr() {
    __log.debug "${@}"
    "${@}" 2>&99
}

# @description Run another script with internal `log()`, preserving log levels & exit code
# @arg $1 string Command or function
# @arg $@ any[]? Arguments
# @stdin Depends on comamnd or function
# @stdout Log message(s)
# @stderr Log message(s) & unformatted text (debug)
# @exitcode integer Result of command or function
log.exec_nested() {
    __log.debug "${@}"

    local result
    result="$(mktemp)"

    local line result
    {
        NO_COLOR="1" "${@}" 2>&1
        printf '%d\n' "$?" > "${result}"
    } | while IFS="" read -r line || [[ -n "${line}" ]]; do
        local lvl is_fmt msg
        lvl=""
        is_fmt="0"

        case "${line}" in
        "<"[0-7]">"*)
            is_fmt="1"
            lvl="${line%%>*}"
            lvl="${lvl:1}"
            msg="${line#*>}"
            ;;
        *'|'*"|"*)
            lvl="${line#*|}"
            lvl="${lvl%%|*}"
            lvl="${lvl%%[[:space:]]*}"

            case "${lvl}" in
            "EMERGENCY" | "ALERT" | "CRITICAL" | "ERROR" | "WARNING" | "NOTICE" | "INFO" | "DEBUG")
                is_fmt="1"
                msg="${line#*|}"
                msg="${msg#*|}"
                ;;
            esac
            ;;
        esac

        if ((is_fmt == 1)); then
            log "${lvl}" "${1##*/}: ${msg}"
        else
            log debug "${1##*/}: ${line}"
        fi
    done

    local rv
    rv="$(< "${result}")"
    rm --force "${result}"

    return "${rv:-0}"
}

# @section Cleanup
# @description Cleanup logging facilities

# @description Cleanup file descriptions & notify errors if available
# @noargs
# @stderr Log message if errorlist not handled by `notify()`
# @exitcode 0 Successfully cleaned up
# @exitcode 1 Failed to cleanup
log.cleanup() {
    exec 98>&-
    exec 99>&-
    ((${#__LOG_FD_PID[@]} > 0)) \
        && wait "${__LOG_FD_PID[@]}"

    if [[ -s "${__LOG_ERRLOG}" ]]; then
        if command -v 'notify' &> /dev/null; then
            notify
        else
            log warn "Cleanup: No 'notify()' utility to report errorlist."
            set -- "1"
        fi
        rm --force "${__LOG_ERRLOG}"
    fi

    return "${1:-0}"
}
