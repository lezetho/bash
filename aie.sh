#!/usr/bin/env bash
set -Eeuo pipefail

readonly app_dir="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
readonly icon_dir="${XDG_DATA_HOME:-$HOME/.local/share/icons/hicolor}"

info() { printf '\033[1;34m::\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31mx\033[0m %s\n' "$*" >&2; exit 1; }

usage() {
    cat <<'EOF'
Usage: aie [options] file.appimage

Options:
    -h, --help     Show this message
EOF
}

install() {
    local input="$1"
    local source

    [[ -f "$input" ]] || die "\"$input\" is not a file"
    [[ "$input" == *.AppImage ]] || die "\"$input\" is not an AppImage"
    source="$(realpath -- "$input")"
}

main() {
    while (($#)); do
        case "$1" in
            -h|--help)
                usage
                exit 0
                ;;
            --)
                shift
                break
                ;;
            -*)
                warn "Unknown option: $1 (see --help)"
                exit 1
                ;;
            *)
                break
                ;;
        esac
    done

    if (($# == 0)); then
        usage >&2
        exit 1
    fi

    install "$@"
}

main "$@"