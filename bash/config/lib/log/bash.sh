#!/usr/bin/env bash
# @name lib.log.bash
# @brief Hand-rolled logging framework in Bash for traditional & systemd scripts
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
#   - `$__LOG_ERRFILE`: Path to temporary file containing all unformatted error+ messages
#     - Consumed by `notify()`, if present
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
    ((LOG_DAEMON == 1)) \
        && return 1

    [[ -n "${NO_COLOR}" && "${NO_COLOR}" == "1" ]] \
        && return 1

    [[ -t 1 ]] \
        || return 1

    case "${TERM:-dumb}" in
    "dumb" | "")
        return 1
        ;;
    esac

    command -v 'tput' &> /dev/null \
        || return 1

    local colors
    colors="$(tput colors 2> /dev/null)"
    ((${colors:-0} <= 0)) \
        && return 1

    return 0
}

# @description Setup log/lock files & redirection
# @noargs
# @exitcode 0 Successfully setup
# @exitcode 1 Failed to create lockfile directory when log=/dev/null
# @exitcode 2 Failed to create log/lock directory
# @exticode 3 Failed to create logfile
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

        [[ -z "${LOG_ERRLOG}" ]] \
            || LOG_ERRLOG="${LOG_FILE%.*}.err"

        case "${LOG_FILE}" in
        "/dev/null"*)
            __LOG_LOCKFILE="${HOME}/.local/${SCRIPT_NAME%.*}.lock"
            mkdir -p "${__LOG_LOCKFILE%/*}" 2> /dev/null \
                || return 1
            ;;
        *)
            __LOG_LOCKFILE="${LOG_FILE}.lock"

            mkdir -p "${LOG_FILE%/*}" 2> /dev/null \
                || return 2

            touch -a "${LOG_FILE}" 2> /dev/null \
                || return 3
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
# @arg $1 string? Log level (default: info)
# @arg $@ any[]? Messages to be written
# @stdin Messages to be written
# @stdout Non-error log messages
# @stderr Error log messages
# @exitcode 0
log() {
    (($# > 1)) \
        && log "${1}" < <(printf '%s\n' "${@:2}")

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
        [[ "${LOG_DEBUG}" == "1" ]] \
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

    local -a lines
    case "${name}" in
    "EMERGENCY" | "ALERT" | "CRITICAL" | "ERROR" | "DEBUG")
        __log.logger >&2
        ;;
    "WARNING" | "NOTICE" | "INFO")
        __log.logger
        ;;
    esac

    case "${name}" in
    "EMERGENCY" | "ALERT" | "CRITICAL" | "ERROR")
        printf '%s\n' "${lines[@]}" >> "${LOG_ERRLOG:-/dev/null}"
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

# @description
#   Run a script with its own log() utilities:
#
#   - Handles both formatted & unformatted stdout/stderr streams
#   - Retails nested script's log levels for formatted text
#   - Marks unformatted text as debug-level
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
log.cleanup() {
    exec 98>&-
    exec 99>&-
    ((${#__LOG_FD_PID[@]} > 0)) \
        && wait "${__LOG_FD_PID[@]}"

    if [[ -s "${LOG_ERRLOG}" ]]; then
        if declare -F 'notify' &> /dev/null; then
            notify
        else
            log warn "Cleanup: No 'notify()' to report errorlist."
            set -- "1"
        fi
        rm --force "${LOG_ERRLOG}"
    fi

    return 0
}
