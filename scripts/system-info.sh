#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname -- "$SCRIPT_DIR")"

LOG_DIR="$PROJECT_DIR/logs"
DEFAULT_REPORT_FILE="$LOG_DIR/system-report.txt"
REPORT_FILE="$DEFAULT_REPORT_FILE"
OUTPUT_SET=false

usage() {
    printf 'Usage: %s [--help] [--output FILE]\n' "$0"
    printf '\n'
    printf 'Options:\n'
    printf '  --help          Show this help message\n'
    printf '  --output FILE   Write report to FILE instead of the default path\n'
}

generate_report() {
    {
        printf '===== SYSTEM INFORMATION =====\n\n'

        printf 'Hostname:\n'
        hostname || return 1
        printf '\n'

        printf 'Operating system:\n'
        if [[ -r /etc/os-release ]]; then
            . /etc/os-release
            printf '%s\n' "${PRETTY_NAME:-OS name unavailable}"
        else
            printf 'OS information unavailable\n'
        fi
        printf '\n'

        printf 'Kernel:\n'
        uname -r || return 1
        printf '\n'

        printf 'Uptime:\n'
        LC_ALL=C uptime -p || return 1
        printf '\n'

        printf 'Current user:\n'
        whoami || return 1
        printf '\n'

        printf 'Disk usage:\n'
        LC_ALL=C df -h / || return 1
        printf '\n'

        printf 'Memory usage:\n'
        LC_ALL=C free -h || return 1
    }
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --help)
            usage
            exit 0
            ;;

        --output)
            if [[ "$OUTPUT_SET" == true ]]; then
                printf 'ERROR: --output may only be specified once.\n' >&2
                exit 2
            fi

            if [[ $# -lt 2 || -z "$2" ]]; then
                printf 'ERROR: --output requires a file path.\n' >&2
                exit 2
            fi

            REPORT_FILE="$2"
            OUTPUT_SET=true
            shift 2
            ;;

        *)
            printf 'ERROR: Unknown argument: %s\n' "$1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

# Create the default logs directory when necessary.
if [[ "$REPORT_FILE" == "$DEFAULT_REPORT_FILE" ]]; then
    if ! mkdir -p -- "$LOG_DIR"; then
        printf "ERROR: Cannot create log directory '%s'.\n" "$LOG_DIR" >&2
        exit 1
    fi
fi

REPORT_DIR="$(dirname -- "$REPORT_FILE")"

# The parent directory must already exist for custom output paths.
if [[ ! -d "$REPORT_DIR" ]]; then
    printf "ERROR: Output directory '%s' does not exist.\n" "$REPORT_DIR" >&2
    exit 1
fi

# Prevent moving the temporary file inside an existing directory.
if [[ -d "$REPORT_FILE" ]]; then
    printf "ERROR: Output path '%s' is a directory.\n" "$REPORT_FILE" >&2
    exit 1
fi

TEMP_FILE="$(mktemp "$REPORT_DIR/.system-info.XXXXXX")" || {
    printf "ERROR: Cannot create temporary file in '%s'.\n" "$REPORT_DIR" >&2
    exit 1
}

cleanup() {
    rm -f -- "$TEMP_FILE"
}

trap cleanup EXIT

if ! generate_report > "$TEMP_FILE"; then
    printf 'ERROR: Failed to generate system report.\n' >&2
    exit 1
fi

# Replace the destination atomically within the same filesystem.
if ! mv -f -- "$TEMP_FILE" "$REPORT_FILE"; then
    printf "ERROR: Cannot replace report '%s'.\n" "$REPORT_FILE" >&2
    exit 1
fi

trap - EXIT

cat -- "$REPORT_FILE"
