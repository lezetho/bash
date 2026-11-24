#!/usr/bin/env bash
set -Eeuo pipefail

readonly app_dir="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
readonly icon_dir="${XDG_DATA_HOME:-$HOME/.local/share/icons/hicolor}"

usage() {
    cat <<'EOF'
Usage: aie [options] file.appimage

Options:
    -h, --help     Show this message
EOF
}

main() {
    if [[ $# -eq 0 || "$1" == "-h" || "$1" == "--help" ]]; then
        usage >&2
        exit 1
    fi

    case "$1" in
        -h|--help)
            usage
            exit 0
            ;;
        *)
    esac
}

main