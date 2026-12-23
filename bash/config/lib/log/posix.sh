#!/bin/sh
# @name log.posix
# @brief Logging framework for POSIX-compatible shells
# @description
#   Standardized DIY logging framework for POSIX shells
#
#   The following variables are required to be set prior to sourcing:
#
#   - `$SCRIPT_NAME`: Basename of calling script (e.g. `foo.sh`)
#
#   Configuration handled through environment variables:
#
#   - `$LOG_FILE`: Absolute path to logfile
#   - `$LOG_ERRLOG`: Absolute path to temporary errors file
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
#   - `${__LOG_FD_PID[@]}`: Array of `exec ...` PIDs for stream redirection, see `exec_*()` functions
#   - `${__LOG_PID_STDOUT}`: PID for stdout redirection (mkfifo)
#   - `${__LOG_PID_STDERR}`: PID for stderr redirection (mkfifo)
#   - `$__LOG_ERRFILE`: Path to temporary file containing all unformatted error+ messages
#     - Consumed by `notify()`, if present
#   - `$__LOG_LOCKFILE`: Absolute path to lockfile, if enabled

# @section Setup
# @description Initialize logging facilities

# @description Detect color support, respects $NO_COLOR
# @noargs
# @exitcode 0 Supported
# @exitcode 1 Unsupported
__logger_use_color() {
    [ -n "${NO_COLOR}" ] && return 1
    [ -t 1 ] || return 1

    case "${TERM:-dumb}" in
    "dumb" | "")
        return 1
        ;;
    esac

    if command -v 'tput' > /dev/null 2>&1; then
        colors="$(tput colors 2> /dev/null)"
        if [ "${colors:-0}" -le 0 ]; then
            unset colors
            return 1
        fi
        unset colors
    fi

    return 0
}

# @description
#   Determine if ANSI formatting is supported & should be used.
#   Responses `$NO_COLOR` if defined.
#
# @noargs
# @exitcode 0 ANSI formatting is supported
# @exitcode 1 ANSI formatting not supported or disabled
# @internal
__log_ansi() {
    # daemon/journald
    [ "${LOG_DAEMON:-0}" = "1" ] \
        && return 1

    [ "${NO_COLOR:-0}" = "1" ] \
        && return 1

    # stdin is a terminal
    [ -t 1 ] \
        || return 1

    [ "${TERM:-dumb}" = "dumb" ] \
        && return 1

    command -v 'tput' > /dev/null 2>&1 \
        || return 1

    set -- "$(tput colors 2> /dev/null)"
    [ "${1:-0}" -le 0 ] \
        && return 1

    return 0
}

# @description Setup log/lock files & redirection
# @noargs
# @set LOG_ANSI If unset or 'auto', calls __log.ansi() to determine ANSI support
# @set LOG_FILE If unset, set user-accessible logfile path
# @set __LOG_ERRLOG Temporary file containing errors
# @set __LOG_LOCKFILE Logfile lock
# @set __LOG_PID_STDOUT PID of stdout redirect (fd8)
# @set __LOG_PID_STDERR PID of stderr redirect (fd9)
# @exitcode 0 Successfully setup
# @exitcode 1 Failed to create log/lock directory
# @exitcode 2 Failed to create logfile(s)
# @exitcode 3 Failed to create mkfifo directory
# @exitcode 4 Failed to mkfifo
log_init() {
    if [ "${LOG_DAEMON:-0}" = "1" ]; then
        unset LOG_FILE LOG_ANSI __LOG_LOCKFILE
    else
        LOG_ANSI="$(printf '%s' "${LOG_ANSI:-auto}" | tr '[:upper:]' '[:lower:]')"
        if [ "${LOG_ANSI}" = "auto" ]; then
            LOG_ANSI="never"
            __log_ansi \
                && LOG_ANSI="always"
        fi

        if [ -z "${LOG_FILE}" ]; then
            case "$(id -u)" in
            0) LOG_FILE="/var/log" ;;
            *) LOG_FILE="${HOME}/.local/logs" ;;
            esac
            LOG_FILE="${LOG_FILE}/${SCRIPT_NAME%.*}/${SCRIPT_NAME%.*}.log"
        fi

        case "${LOG_FILE}" in
        "/dev/null"*)
            __LOG_ERRLOG="${HOME}/.local/state/${SCRIPT_NAME%.*}/${SCRIPT_NAME%.*}.err"
            mkdir -p "${__LOG_ERRLOG%/*}" 2> /dev/null \
                || return 1

            touch -a "${__LOG_ERRLOG}" 2> /dev/null \
                || return 2

            __LOG_LOCKFILE="${__LOG_ERRLOG%.*}.log.lock"
            mkdir -p "${__LOG_LOCKFILE%.*}" 2> /dev/null \
                || return 1
            ;;
        *)
            __LOG_ERRLOG="${LOG_FILE%.*}.err"
            __LOG_LOCKFILE="${LOG_FILE}.lock"

            mkdir -p "${LOG_FILE%/*}" 2> /dev/null \
                || return 1
            mkdir -a "${LOG_FILE}" "${__LOG_ERRLOG}" 2> /dev/null \
                || return 2
            ;;
        esac
    fi

    # Setup named pipes
    if ! pipedir="$(mktemp -d)"; then
        log crit "Setup: Cannot create tempdir for named pipes!"
        unset pipedir
        return 3
    fi

    if ! mkfifo "${pipedir}/stdout" "${pipedir}/stderr" > /dev/null 2>&1; then
        log crit "Setup: Cannot create named pipe(s)!"
        rm -rf "${pipedir}"
        unset pipedir
        return 4
    fi

    log info < "${pipedir}/stdout" &
    __LOG_PID_STDOUT="$!"

    log warn < "${pipedir}/stderr" &
    __LOG_PID_STDERR="$!"

    exec 8> "${pipedir}/stdout" 9> "${pipedir}/stderr"
    rm -rf "${pipedir}"
    unset pipedir

    return 0
}

# @section Log Writers
# @description Log writers

# @description Traditional logging to stdout & logfile, intended to be called by log()
# @noargs
# @set lines Append unformatted line(s) to array, for error recording
# @see log()
# @interal
__log_logger() {
    # @internal
    __log_logger_file() {
        printf '%s|%-9s|%s\n' "$@" >> "${LOG_FILE:-/dev/null}"
    }

    if [ -n "${__LOG_LOCKFILE}" ] && [ -d "${__LOG_LOCKFILE%/*}" ]; then
        # @internal
        # shellcheck disable=SC2329
        __log_logger_file() {
            flock 7
            printf '%s|%-9s|%s\n' "$@" >> "${LOG_FILE:-/dev/null}"
        } 7>> "${__LOG_LOCKFILE}"
    fi

    while IFS="" read -r line || [ -n "${line}" ]; do
        printf '%s\n' "${line}" >> "${lines}"
        stamp="$(date '+%Y-%m-%dT%H:%M:%S%z')"
        printf '%s|%b%-9s%b|%s\n' \
            "${stamp}" "${fmt}" "${name}" "${clear}" "${line}"

        __log_logger_file "${stamp}" "${name}" "${line}"
    done

    unset -f __logger_log_file
    unset line stamp

    return 0
}

# If journald support requests, use jourland-style logging
if [ "${LOG_DAEMON:-0}" = "1" ]; then
    # @description Journald logging to stdout, intended to be called by log()
    # @noargs
    # @set lines Append unformatted line(s) to array, for error recording
    # @see log()
    # @interal
    __log_logger() {
        while IFS="" read -r line || [ -n "${line}" ]; do
            printf '%s\n' "${line}" >> "${lines}"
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
    if [ $# -gt 1 ]; then
        case "$(printf '%s' "${1}" | tr '[:upper:]' '[:lower:]')" in
        0 | "emerg" | "emergency" | \
            1 | "alert" | \
            2 | "crit" | "critical" | \
            3 | "err" | "error" | \
            4 | "warn" | "warning" | \
            5 | "notice" | \
            6 | "info" | \
            7 | "debug")
            short="${1}"
            shift
            printf '%s\n' "$@" | log "${short}"
            unset short
            ;;
        *)
            printf '%s\n' "$@" | log "info"
            ;;
        esac
    fi

    clear='\033[0m'
    case "$(printf '%s' "${1}" | tr '[:upper:]' '[:lower:]')" in
    0 | "emerg" | "emergency")
        fmt='\033[1;31m'
        name="EMERGENCY"
        lvl="0"
        ;;
    1 | "alert")
        fmt='\033[1;36m'
        name="ALERT"
        lvl="1"
        ;;
    2 | "crit" | "critical")
        fmt='\033[1;33m'
        name="CRITICAL"
        lvl="2"
        ;;
    3 | "err" | "error")
        fmt='\033[0;31m'
        name="ERROR"
        lvl="3"
        ;;
    4 | "warn" | "warning")
        fmt='\[0;33m'
        name="WARNING"
        lvl="4"
        ;;
    5 | "notice")
        fmt='\033[0;32m'
        name="NOTICE"
        lvl="5"
        ;;
    7 | "debug")
        [ "${LOG_DEBUG:-0}" = "1" ] \
            || return 0
        fmt='\033[1;35m'
        name="DEBUG"
        lvl="7"
        ;;
    *)
        fmt='\033[1;37m'
        name="INFO"
        lvl="6"
        ;;
    esac

    [ "$(printf '%s' "${LOG_ANSI}" | tr '[:upper:]' '[:lower:]')" = "always" ] \
        || unset fmt clear

    lines="/dev/null"
    case "${name}" in
    "EMERGENCY" | "ALERT" | "CRITICAL" | "ERROR")
        lines="$(mktemp)"
        __log_logger >&2
        cat "${lines}" >> "${__LOG_ERRLOG:-/dev/null}"
        rm -f "${lines}"
        ;;
    "WARNING" | "DEBUG")
        __log_logger >&2
        ;;
    "NOTICE" | "INFO")
        __log_logger
        ;;
    esac
    unset lines

    unset rgb lvl line stamp
    return 0
}

# @description Log args as emergency-level, then early-exit
# @arg $@ string[]? Cause for early exit, defaults to "Unknown Cause"
# @stderr Log message(s)
# @exitcode 1
# @see log()
die() {
    [ "$#" -gt 0 ] \
        || set -- "Unknown Cause"

    log emerg "$@"
    exit 9
}

# @section Exec Logging
# @description Execute & log stdout/stderr streams

# @description Log a command & its arguments as debug-level
# @arg $1 string Command or Function
# @arg $@ any[]? Argument(s)
# @stderr Debug message, if enabled
# @exitcode 0
# @internal
__log_exec_dbg() {
    log debug "EXEC: $*"
}

# @description Run a command & stream stdout/stderr to log()
# @arg $@ any[]? Command/Function & arguments
# @stdin Depends on command
# @stdout Stream as info logs
# @stderr Stream as warning logs
# @exitcode integer Command exit-code
log_exec() {
    __log_exec_dbg "$@"
    "$@" 1>&8 2>&9
}

# @description Run a command & stream stdout to log()
# @arg $@ any[]? Command/Function & arguments
# @stdin Depends on command
# @stdout Stream as info logs
# @stderr Unchanged stderr stream
# @exitcode integer Command exit-code
log_exec_stdout() {
    __log_exec_dbg "$@"
    "$@" 1>&8
}

# @description Run a command & stream stderr to log()
# @arg $@ any[]? Command/Function & arguments
# @stdin Depends on command
# @stdout Unchanged stdout stream
# @stderr Stream as warning logs
# @exitcode integer Command exit-code
log_exec_stderr() {
    __log_exec_dbg "$@"
    "$@" 2>&9
}

# @description Run another script with internal `log()`, preserving log levels & exit code
# @arg $1 string Command or function
# @arg $@ any[]? Arguments
# @stdin Depends on comamnd or function
# @stdout Log message(s)
# @stderr Log message(s) & unformatted text (debug)
# @exitcode integer Result of command or function
log_exec_nested() {
    result_file="$(mktemp)"

    __log_exec_dbg "${@}"

    {
        NO_COLOR="1" "${@}"
        printf '%d\n' "$?" > "${result_file}"
    } 2>&1 | while IFS="" read -r line || [ -n "${line}" ]; do
        is_fmt="0"
        lvl="0"
        msg="0"

        case "${line}" in
        '<'[0-7]'>'*)
            is_fmt="1"
            lvl="${line#*<}"
            lvl="${lvl%%>*}"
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

        if [ "${is_fmt}" = "1" ]; then
            log "${lvl}" "${1##*/}: ${msg}"
        else
            log debug "${1##*/}: ${line}"
        fi
    done

    result="$(cat "${result_file}")"
    rm -f "${result_file}"

    set -- "${result:-0}"
    unset result_file line is_fmt lvl msg result
    return "${1}"
}

# @section Cleanup
# @description Cleanup logging facilities

# @description Cleanup file descriptions & notify errors if available
# @noargs
# @stderr Log message if errorlist not handled by `notify()`
# @exitcode 0 Successfully cleaned up
# @exitcode 1 Failed to cleanup
log_cleanup() {
    exec 8>&-
    exec 9>&-

    [ -n "${LOG_PID_STDOUT}" ] \
        && wait "${LOG_PID_STDOUT}"
    [ -n "${LOG_PID_STDERR}" ] \
        && wait "${LOG_PID_STDERR}"

    if [ -s "${__LOG_ERRLOG}" ]; then
        if command -v 'notify' > /dev/null 2>&1; then
            notify
        else
            log warn "Cleanup: No 'notify' utility to report errorlist."
            set -- "1"
        fi
    fi
    rm -f "${__LOG_ERRLOG}"

    return "${1:-0}"
}
