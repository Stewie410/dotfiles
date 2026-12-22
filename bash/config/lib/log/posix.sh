#!/bin/sh
# @name liblog.posix
# @brief Standardized hand-rolled logging framework in POSIX shell
# @description
#   Hand-rolled logging standard for POSIX shell, with ANSI support

# @section Setup
# @description Init/Setup logging facilities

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
log_init() {
    use_color="$(printf '%s' "${LOGGER_USE_COLOR:-auto}" | tr '[:upper:]' '[:lower:]')"
    case "${use_color}" in
    "always" | "yes")
        LOGGER_USE_COLOR="always"
        ;;
    "never" | "no")
        LOGGER_USE_COLOR="never"
        ;;
    *)
        LOGGER_USE_COLOR="never"
        __logger_use_color && LOGGER_USE_COLOR="always"
        ;;
    esac
    unset use_color

    if [ -z "${LOGGER_LOGFILE}" ]; then
        case "$(id --user)" in
        0) LOGGER_LOGFILE="/var/log" ;;
        *) LOGGER_LOGFILE="${HOME}/.local/logs" ;;
        esac

        name="$(basename "${0}")"
        LOGGER_LOGFILE="${LOGGER_LOGFILE}/${name%.*}/${name%.*}.log"
        unset name
    fi

    (
        set -e
        mkdir --parents "${LOGGER_LOGFILE%/*}"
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
    if [ "$#" -gt 1 ]; then
        short="${1}"
        shift
        printf '%s\n' "${@}" | log "${short}"
        unset short
        return 0
    fi

    case "$(printf '%s' "${1}" | tr '[:upper:]' '[:lower:]')" in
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
        [ "${LOGGER_DEBUG:-0}" -eq 1 ] || return 0
        rgb='\e[1;35m'
        lvl="DEBUG"
        ;;
    esac

    [ "${LOGGER_USE_COLOR}" = "always" ] || unset rgb

    lines="$(mktemp)"
    while read -r line; do
        printf '%s\n' "${line}" >> "${lines}"
        stamp="$(date '+%Y-%m-%dT%H:%M:%S%z')"
        printf '%s|%b%-9s\e[0m|%s\n' "${stamp}" "${rgb}" "${lvl}" "${line}"
        printf '%s|%-9s|%s\n' "${stamp}" "${lvl}" "${line}" \
            >> "${LOGGER_LOGFILE:-/dev/null}"
    done

    case "${lvl}" in
    "EMERGENCY" | "ALERT" | "CRITICAL" | "ERROR")
        cat "${lines}" >> "${LOGGER_ERR:-/dev/null}"
        ;;
    esac

    unset rgb lvl lines line stamp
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
alert() {
    log "alert" "${@}" >&2
}

# @description Write args or stdin as CRITICAL
# @arg $@ string[]? Line(s)
# @stdin Line(s)
# @stderr Log message(s)
# @see log()
critical() {
    log "crit" "${@}" >&2
}

# @description Write args or stdin as ERROR
# @arg $@ string[]? Line(s)
# @stdin Line(s)
# @stderr Log message(s)
# @see log()
error() {
    log "err" "${@}" >&2
}

# @description Write args or stdin as WARNING
# @arg $@ string[]? Line(s)
# @stdin Line(s)
# @stderr Log message(s)
# @see log()
warning() {
    log "warn" "${@}" >&2
}

# @description Write args or stdin as NOTICE
# @arg $@ string[]? Line(s)
# @stdin Line(s)
# @stdout Log message(s)
# @see log()
notice() {
    log "notice" "${@}"
}

# @description Write args or stdin as INFO
# @arg $@ string[]? Line(s)
# @stdin Line(s)
# @stdout Log message(s)
# @see log()
info() {
    log "info" "${@}"
}

# @description Write args or stdin as DEBUG
# @arg $@ string[] Line(s)
# @stdin Line(s)
# @stdout Log message(s)
# @see log()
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
    [ "$#" -gt 0 ] || set -- "Unknown Cause"
    emergency "${@}"
    exit 99
}

# @section Execute & Log stdout/stderr
# @description Execute & log stdout/stderr of commands or functions

# @description Write to-be-executed command as unquoted string
# @arg $1 string Command or function to be executed
# @arg $@ any[]? Command or function arguments
# @stdout Debug log message
# @see debug()
# @see log()
# @internal
__logger_exec_debug() {
    debug "EXEC: $*"
}

# @description Setup named pipes for exec_*() functions
# @noargs
# @stdout CSV as: "<fifo-dir>,<stdout-fifo-pid>,<stderr-fifo-pid>"
# @stderr Log message(s) on error
# @exitcode 0 Successfully setup named pipes
# @exitcode 1 Failed to setup
# @internal
__logger_setup_fifo() {
    if ! pipedir="$(mktemp -d)" > /dev/null 2>&1; then
        critical "Cannot create tempdir for named pipes!"
        unset pipedir
        return 1
    fi

    stdout="${pipedir}/stdout"
    stderr="${pipedir}/stderr"

    if ! mkfifo "${stdout}" "${stderr}" > /dev/null 2>&1; then
        critical "Cannot create named pipes!"
        rm --recursive --force "${pipedir}"
        unset pipedir stdout stderr
        return 1
    fi

    log info < "${stdout}" &
    pid_stdout="$!"
    log err < "${stderr}" &
    pid_stderr="$!"

    printf '%s,%s,%s\n' "${pipedir}" "${pid_stdout}" "${pid_stderr}"
    unset pipedir stdout stderr pid_stdout pid_stderr

    return 0
}

# @description Cleanup named pipes for exec_*() functions
# @arg $1 string Path to FIFO directory
# @arg $2 integer Stdout-FIFO PID
# @arg $3 integer Stderr-FIFO PID
# @exitcode 0
__logger_close_fifo() {
    (
        # Assume logs flushed at ~30s
        sleep 30
        kill "${2}" "${3}" 2> /dev/null
    ) &
    watchdog="$!"
    wait "${2}" "${3}"
    kill "${watchdog}" 2> /dev/null

    rm --recursive --force "${1}"
    unset watchdog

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
    if ! fifo_setup="$(__logger_setup_fifo)"; then
        unset fifo_setup
        return 1
    fi

    pipedir="${fifo_setup%%,*}"
    pid_stdout="${fifo_setup#*,}"
    pid_stdout="${pid_stdout%,*}"
    pid_stderr="${fifo_setup##*,}"

    __logger_exec_debug "${@}"

    "${@}" 1> "${pipedir}/stdout" 2> "${pipedir}/stderr"
    result="$?"

    __logger_close_fifo "${pipedir}" "${pid_stdout}" "${pid_stderr}"
    unset fifo_setup pipedir pid_stdout pid_stderr

    return "${result:-0}"
}

# @description Run a command or function, log only stdout with log()
# @arg $1 string Command or function
# @arg $@ any[]? Arguments
# @stdin Command or function input
# @stdout Stdout as log message(s)
# @stderr Unchanged stderr stream
# @exitcode integer Command's exit code
exec_stdout() {
    if ! fifo_setup="$(__logger_setup_fifo)"; then
        unset fifo_setup
        return 1
    fi

    pipedir="${fifo_setup%%,*}"
    pid_stdout="${fifo_setup#*,}"
    pid_stdout="${pid_stdout%,*}"
    pid_stderr="${fifo_setup##*,}"

    __logger_exec_debug "${@}"

    "${@}" 1> "${pipedir}/stdout"
    result="$?"

    __logger_close_fifo "${pipedir}" "${pid_stdout}" "${pid_stderr}"
    unset fifo_setup pipedir pid_stdout pid_stderr

    return "${result:-0}"
}

# @description Run a command or function, log only stderr with log()
# @arg $1 string Command or function
# @arg $@ any[]? Arguments
# @stdin Command or function input
# @stdout Unchanged stdout stream
# @stderr Stderr as log message(s)
# @exitcode integer Command's exit code
exec_stderr() {
    if ! fifo_setup="$(__logger_setup_fifo)"; then
        unset fifo_setup
        return 1
    fi

    pipedir="${fifo_setup%%,*}"
    pid_stdout="${fifo_setup#*,}"
    pid_stdout="${pid_stdout%,*}"
    pid_stderr="${fifo_setup##*,}"

    __logger_exec_debug "${@}"

    "${@}" 2> "${pipedir}/stderr"
    result="$?"

    __logger_close_fifo "${pipedir}" "${pid_stdout}" "${pid_stderr}"
    unset fifo_setup pipedir pid_stdout pid_stderr

    return "${result:-0}"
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
    result_file="$(mktemp)"

    __logger_exec_debug "${@}"

    {
        "${@}"
        printf '%d' "$?" > "${result_file}"
    } 2>&1 | while read -r line; do
        lvl=""
        is_formatted="0"
        case "${line}" in
        *'|'*"|"*)
            lvl="${line#*|}"
            lvl="${lvl%%|*}"
            lvl="${lvl%%[[:space:]]*}"

            case "${lvl}" in
            "EMERGENCY" | \
                "ALERT" | \
                "CRITICAL" | \
                "ERROR" | \
                "WARNING" | \
                "NOTICE" | \
                "INFO" | \
                "DEBUG")
                is_formatted="1"
                ;;
            esac
            ;;
        esac

        if [ "${is_formatted}" -eq 1 ]; then
            msg="${line#*|}"
            msg="${msg#*|}"

            case "${lvl}" in
            "INFO" | "NOTICE" | "DEBUG")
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
    unset line lvl msg is_formatted

    result="$(cat "${result_file}")"
    rm --force "${result_file}"
    unset result_file

    return "${result:-0}"
}
