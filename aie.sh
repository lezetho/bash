#!/usr/bin/env bash
set -Eeuo pipefail

readonly app_dir="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
readonly icon_dir="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor"
readonly install_dir="${XDG_DATA_HOME:-$HOME/.local/share}/appimages"

info() { printf '\033[1;34m::\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31mx\033[0m %s\n' "$*" >&2; exit 1; }
success() { printf '\033[1;32m✓\033[0m %s\n' "$*"; }

usage() {
    cat <<'EOF'
Usage: aie [options] file.appimage
       aie --uninstall name

Options:
    -u, --uninstall name   Remove an installed app
        --completion       Print the bash completion script
    -h, --help             Show this message
EOF
}

completion() {
    cat <<'EOF'
_aie() {
    local cur prev dir
    cur="${COMP_WORDS[COMP_CWORD]}"
    prev="${COMP_WORDS[COMP_CWORD-1]}"
    dir="${XDG_DATA_HOME:-$HOME/.local/share}/appimages"

    if [[ "$prev" == -u || "$prev" == --uninstall ]]; then
        compopt +o filenames 2>/dev/null || true
        mapfile -t COMPREPLY < <(compgen -W "$(ls -1 "$dir" 2>/dev/null)" -- "$cur")
        return
    fi

    if [[ "$cur" == -* ]]; then
        mapfile -t COMPREPLY < <(compgen -W "-u --uninstall --completion -h --help" -- "$cur")
        return
    fi

    mapfile -t COMPREPLY < <(
        compgen -f -X '!*.[aA][pP][pP][iI][mM][aA][gG][eE]' -- "$cur"
        compgen -d -- "$cur"
    )
}

complete -o filenames -F _aie aie aie.sh
EOF
}

slugify() {
    printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -cs '[:alnum:]' '-' | sed 's/^-//; s/-$//'
}

install_app() {
    local input="$1"
    local source tmp root appname slug icon

    [[ -f "$input" ]] || die "\"$input\" is not a file"
    [[ "${input,,}" == *.appimage ]] || die "\"$input\" is not an AppImage"

    source="$(realpath "$input")"
    tmp="$(mktemp -d)"
    trap "rm -rf '$tmp'" EXIT

    chmod +x "$source"
    (cd "$tmp" && "$source" --appimage-extract >/dev/null) || die "Could not extract \"$input\""

    root="$tmp/squashfs-root"
    [[ -d "$root" ]] || die "Could not extract \"$input\""

    appname="$(grep -hm1 '^Name=' "$root"/*.desktop 2>/dev/null | cut -d= -f2 || true)"
    appname="${appname:-$(basename "${source%.*}")}"
    slug="$(slugify "$appname")"
    icon="$(ls "$root"/.DirIcon "$root"/*.png 2>/dev/null | head -n 1 || true)"

    mkdir -p "$app_dir" "$icon_dir" "$install_dir"

    if [[ -n "$icon" ]]; then
        cp -L "$icon" "$icon_dir/$slug.png"
    fi

    rm -rf "${install_dir:?}/$slug"
    mv "$root" "$install_dir/$slug"

    cat >"$app_dir/$slug.desktop" <<EOF
[Desktop Entry]
Name=$appname
Exec="$install_dir/$slug/AppRun" %U
Icon=$icon_dir/$slug.png
Type=Application
Terminal=false
Categories=Utility;
EOF

    update-desktop-database "$app_dir" 2>/dev/null || true
    success "Installed $appname to $install_dir/$slug"
}

uninstall_app() {
    local query slug dir name
    local -a matches=()

    query="$(slugify "$1" | tr -d '-')"
    [[ -n "$query" ]] || die "Invalid name: $1"

    for dir in "$install_dir"/*/; do
        [[ -d "$dir" ]] || continue
        name="${dir%/}"
        name="${name##*/}"
        if [[ "${name//-/}" == "$query" ]]; then
            matches=("$name")
            break
        elif [[ "${name//-/}" == "$query"* ]]; then
            matches+=("$name")
        fi
    done

    (( ${#matches[@]} )) || die "\"$1\" is not installed"
    (( ${#matches[@]} == 1 )) || die "\"$1\" is ambiguous: ${matches[*]}"
    slug="${matches[0]}"

    rm -rf -- "${install_dir:?}/$slug" "$app_dir/$slug.desktop" "$icon_dir/$slug.png"

    update-desktop-database "$app_dir" 2>/dev/null || true
    success "Uninstalled $slug"
}

main() {
    while (($#)); do
        case "$1" in
            -u|--uninstall)
                (($# >= 2)) || die "$1 requires a name"
                uninstall_app "$2"
                exit 0
                ;;
            --completion)
                completion
                exit 0
                ;;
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

    install_app "$@"
}

main "$@"