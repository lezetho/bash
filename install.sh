#!/bin/sh
set -eu

base_url="${SCRIPTS_BASE_URL:-https://raw.githubusercontent.com/lezetho/bash/main}"

is_root=0
target_user=""
user_home="$HOME"

if [ "$(id -u)" -eq 0 ]; then
    is_root=1
    if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
        target_user="$SUDO_USER"
        user_home="$(getent passwd "$target_user" | cut -d: -f6)"
        [ -n "$user_home" ] || user_home="$HOME"
    fi
fi

bin_dir="${SCRIPTS_BIN_DIR:-$user_home/.local/bin}"
completion_dir="${XDG_DATA_HOME:-$user_home/.local/share}/bash-completion/completions"

items='aie|aie|Turn any AppImage into a desktop app|aie.sh|1|completion
cloudflared|cloudflared|Cloudflare Tunnel client|cloudflared.sh|0|root,run'

selected=""
notice=""
requested=""
install_all=0
install_defaults=0
installed_user_script=0
cursor=1
count=0
block=0
saved_stty=""
raw_mode=0
key=""
esc=""
nl=""
bold=""
dim=""
red=""
green=""
cyan=""
yellow=""
reset=""

setup_terminal() {
    esc="$(printf '\033')"
    nl="$(printf '\nx')"
    nl="${nl%x}"

    if [ -t 1 ]; then
        bold="$(printf '\033[1m')"
        dim="$(printf '\033[2m')"
        red="$(printf '\033[31m')"
        green="$(printf '\033[32m')"
        cyan="$(printf '\033[36m')"
        yellow="$(printf '\033[33m')"
        reset="$(printf '\033[0m')"
    fi
}

cleanup() {
    if [ "$raw_mode" -eq 1 ]; then
        raw_mode=0
        stty "$saved_stty" </dev/tty 2>/dev/null || true
        printf '\033[?25h'
    fi
}

usage() {
    printf 'Usage: curl -fsSL <url>/install.sh | sh\n'
    printf '       curl -fsSL <url>/install.sh | sh -s -- [options] [script...]\n'
    printf '       curl -fsSL <url>/install.sh | sudo sh\n\n'
    printf 'Options:\n'
    printf '    -l, --list   List available scripts\n'
    printf '    -a, --all    Install every available script without asking\n'
    printf '    -y, --yes    Install the preselected scripts without asking\n'
    printf '    -h, --help   Show this message\n\n'
    printf 'Some scripts require sudo and are unavailable without it.\n'
}

fail() {
    printf '%s└%s  %s%s%s\n' "$dim" "$reset" "$red" "$*" "$reset" >&2
    exit 1
}

tilde() {
    case "$1" in
        "$user_home"/*) printf '~/%s' "${1#"$user_home"/}" ;;
        *) printf '%s' "$1" ;;
    esac
}

have_tty() {
    ( : </dev/tty ) 2>/dev/null
}

as_user() {
    if [ -n "$target_user" ]; then
        sudo -u "$target_user" -H "$@"
    else
        "$@"
    fi
}

item_ids() {
    printf '%s\n' "$items" | cut -d'|' -f1
}

item_field() {
    printf '%s\n' "$items" | awk -F'|' -v id="$1" -v n="$2" '$1 == id { print $n; exit }'
}

item_id_at() {
    item_ids | sed -n "${1}p"
}

has_option() {
    case ",$(item_field "$1" 6)," in
        *",$2,"*) return 0 ;;
    esac
    return 1
}

is_available() {
    [ "$is_root" -eq 1 ] || ! has_option "$1" root
}

available_ids() {
    for available_id in $(item_ids); do
        if is_available "$available_id"; then
            printf '%s\n' "$available_id"
        fi
    done
}

is_selected() {
    case " $selected " in
        *" $1 "*) return 0 ;;
    esac
    return 1
}

all_selected() {
    [ "$(printf '%s\n' "$selected" | wc -w | tr -d ' ')" -eq "$(available_ids | wc -l | tr -d ' ')" ]
}

select_all() {
    selected="$(available_ids | tr '\n' ' ')"
    selected="${selected% }"
}

select_defaults() {
    selected=""
    for default_id in $(available_ids); do
        if [ "$(item_field "$default_id" 5)" = "1" ]; then
            selected="${selected:+$selected }$default_id"
        fi
    done
}

toggle() {
    if is_selected "$1"; then
        selected="$(printf '%s\n' "$selected" | tr ' ' '\n' | grep -vx "$1" | tr '\n' ' ')"
        selected="${selected% }"
    else
        selected="${selected:+$selected }$1"
    fi
}

enter_raw() {
    saved_stty="$(stty -g </dev/tty)"
    raw_mode=1
    stty -icanon -echo min 1 time 0 </dev/tty
    printf '\033[?25l'
}

read_key() {
    key="$(dd bs=1 count=1 2>/dev/null </dev/tty; printf x)"
    key="${key%x}"

    if [ "$key" = "$esc" ]; then
        stty min 0 time 1 </dev/tty
        for _ in 1 2; do
            next="$(dd bs=1 count=1 2>/dev/null </dev/tty; printf x)"
            key="$key${next%x}"
        done
        stty min 1 time 0 </dev/tty
    fi
}

draw_items() {
    index=0
    printf '%s\n' "$items" | while IFS='|' read -r id label desc rest; do
        index=$((index + 1))
        label="$(printf '%-11s' "$label")"

        if is_selected "$id"; then
            box="${green}◼${reset}"
        else
            box="${dim}◻${reset}"
        fi

        if ! is_available "$id"; then
            if [ "$index" -eq "$cursor" ]; then
                hint="${reset}${yellow}(requires sudo)"
            else
                hint="(requires sudo)"
            fi
            printf '%s│  ◻ %s  %s %s%s\n' "$dim" "$label" "$desc" "$hint" "$reset"
        elif [ "$index" -eq "$cursor" ]; then
            printf '%s│%s  %s %s%s%s%s  %s%s%s\n' "$dim" "$reset" "$box" "$bold" "$cyan" "$label" "$reset" "$dim" "$desc" "$reset"
        else
            printf '%s│%s  %s %s  %s%s%s\n' "$dim" "$reset" "$box" "$label" "$dim" "$desc" "$reset"
        fi
    done
}

render() {
    printf '%s◆%s  %sWhat would you like to install?%s\n' "$cyan" "$reset" "$bold" "$reset"
    draw_items
    printf '%s│%s\n' "$dim" "$reset"

    if [ -n "$notice" ]; then
        printf '%s│%s  %s%s%s\n' "$dim" "$reset" "$yellow" "$notice" "$reset"
    else
        printf '%s│  ↑/↓ move · space select · a toggle all · enter confirm%s\n' "$dim" "$reset"
    fi

    printf '%s└%s\n' "$dim" "$reset"
}

erase_menu() {
    printf '\033[%dA\033[J' "$block"
}

select_items() {
    block=$((count + 4))
    enter_raw
    render

    while :; do
        read_key
        notice=""

        case "$key" in
            "${esc}[A"|"${esc}OA"|k)
                if [ "$cursor" -gt 1 ]; then
                    cursor=$((cursor - 1))
                else
                    cursor="$count"
                fi
                ;;
            "${esc}[B"|"${esc}OB"|j)
                if [ "$cursor" -lt "$count" ]; then
                    cursor=$((cursor + 1))
                else
                    cursor=1
                fi
                ;;
            " ")
                current="$(item_id_at "$cursor")"
                if is_available "$current"; then
                    toggle "$current"
                else
                    notice="$current needs sudo: rerun with | sudo sh"
                fi
                ;;
            a)
                if all_selected; then
                    selected=""
                else
                    select_all
                fi
                ;;
            "$nl")
                if [ -n "$selected" ]; then
                    break
                fi
                notice="Select at least one script"
                ;;
            q|"$esc")
                erase_menu
                cleanup
                printf '%s└%s  Cancelled\n' "$dim" "$reset"
                exit 0
                ;;
        esac

        erase_menu
        render
    done

    erase_menu
    cleanup
}

fetch() {
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL "$1" -o "$2"
    elif command -v wget >/dev/null 2>&1; then
        wget -qO "$2" "$1"
    else
        return 1
    fi
}

report() {
    printf '%s│%s  %s✓%s %s %s→ %s%s\n' "$dim" "$reset" "$green" "$reset" "$1" "$dim" "$(tilde "$2")" "$reset"
}

run_installer() {
    printf '%s│%s  %s…%s Installing %s, this can take a minute\n' "$dim" "$reset" "$cyan" "$reset" "$1"

    log="$(mktemp)"
    if ! sh "$2" </dev/null >"$log" 2>&1; then
        cat "$log" >&2
        rm -f "$log" "$2"
        fail "Failed to install $1"
    fi
    rm -f "$log"

    report "$1" "$(command -v "$1" || printf '/usr/local/bin/%s' "$1")"
}

install_command() {
    as_user mkdir -p "$bin_dir"
    chmod 0644 "$2"
    as_user install -m 0755 "$2" "$bin_dir/$1"
    installed_user_script=1

    report "$1" "$bin_dir/$1"

    if has_option "$1" completion; then
        as_user mkdir -p "$completion_dir"
        as_user sh -c '"$1" --completion >"$2"' sh "$bin_dir/$1" "$completion_dir/$1"
        report "$1 completion" "$completion_dir/$1"
    fi
}

install_script() {
    script_id="$1"
    script_url="$base_url/$(item_field "$script_id" 4)"

    tmp="$(mktemp)"
    if ! fetch "$script_url" "$tmp"; then
        rm -f "$tmp"
        fail "Could not download $script_url"
    fi

    if ! head -n 1 "$tmp" | grep -q '^#!'; then
        rm -f "$tmp"
        fail "Downloaded file is not a script: $script_url"
    fi

    if has_option "$script_id" run; then
        run_installer "$script_id" "$tmp"
    else
        install_command "$script_id" "$tmp"
    fi

    rm -f "$tmp"
}

install_selected() {
    printf '%s◇%s  Installing %s\n' "$cyan" "$reset" "$selected"

    for id in $selected; do
        install_script "$id"
    done

    if [ "$installed_user_script" -eq 1 ] && [ -z "$target_user" ]; then
        case ":$PATH:" in
            *":$bin_dir:"*) ;;
            *)
                printf '%s│%s  %s!%s %s is not in your PATH\n' "$dim" "$reset" "$yellow" "$reset" "$(tilde "$bin_dir")"
                ;;
        esac
    fi

    printf '%s│%s\n' "$dim" "$reset"
    printf '%s└%s  %sDone.%s\n' "$dim" "$reset" "$green" "$reset"
}

list_scripts() {
    printf '%s\n' "$items" | while IFS='|' read -r id label desc rest; do
        if has_option "$id" root; then
            desc="$desc (requires sudo)"
        fi
        printf '%-16s %s\n' "$id" "$desc"
    done
}

main() {
    for arg in "$@"; do
        case "$arg" in
            -a|--all) install_all=1 ;;
            -y|--yes) install_defaults=1 ;;
            -l|--list)
                list_scripts
                exit 0
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            -*) fail "Unknown option: $arg" ;;
            *) requested="${requested:+$requested }$arg" ;;
        esac
    done

    setup_terminal
    trap cleanup EXIT
    trap 'exit 130' INT TERM

    count="$(item_ids | wc -l | tr -d ' ')"

    for id in $requested; do
        if [ -z "$(item_field "$id" 1)" ]; then
            fail "Unknown script: $id (available: $(item_ids | tr '\n' ' ' | sed 's/ $//'))"
        fi
        if ! is_available "$id"; then
            fail "$id requires sudo: curl -fsSL $base_url/install.sh | sudo sh -s -- $id"
        fi
    done

    printf '%s┌%s  %sscripts installer%s\n' "$dim" "$reset" "$bold" "$reset"
    printf '%s│%s\n' "$dim" "$reset"

    if [ -n "$requested" ]; then
        selected="$requested"
    elif [ "$install_all" -eq 1 ]; then
        select_all
        for id in $(item_ids); do
            if ! is_available "$id"; then
                printf '%s│%s  %s!%s Skipping %s (requires sudo)\n' "$dim" "$reset" "$yellow" "$reset" "$id"
            fi
        done
    elif [ "$install_defaults" -eq 1 ]; then
        select_defaults
    elif have_tty; then
        select_defaults
        select_items
    else
        select_defaults
        printf '%s│%s  %sNo terminal available, installing the preselected scripts%s\n' "$dim" "$reset" "$dim" "$reset"
    fi

    [ -n "$selected" ] || fail "Nothing selected. Pass script names, or use --all"

    install_selected
}

main "$@"