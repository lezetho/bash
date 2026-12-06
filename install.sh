#!/bin/sh
set -eu

base_url="${SCRIPTS_BASE_URL:-https://raw.githubusercontent.com/lezetho/bash/main}"
bin_dir="${SCRIPTS_BIN_DIR:-$HOME/.local/bin}"
completion_dir="${XDG_DATA_HOME:-$HOME/.local/share}/bash-completion/completions"

items='aie|aie|Turn any AppImage into a desktop app|aie.sh|1|completion'

selected=""
notice=""
requested=""
install_all=0
install_defaults=0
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
    printf '       curl -fsSL <url>/install.sh | sh -s -- [options] [script...]\n\n'
    printf 'Options:\n'
    printf '    -l, --list   List available scripts\n'
    printf '    -a, --all    Install every script without asking\n'
    printf '    -y, --yes    Install the preselected scripts without asking\n'
    printf '    -h, --help   Show this message\n'
}

fail() {
    printf '%s└%s  %s%s%s\n' "$dim" "$reset" "$red" "$*" "$reset" >&2
    exit 1
}

tilde() {
    case "$1" in
        "$HOME"/*) printf '~/%s' "${1#"$HOME"/}" ;;
        *) printf '%s' "$1" ;;
    esac
}

have_tty() {
    ( : </dev/tty ) 2>/dev/null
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

is_selected() {
    case " $selected " in
        *" $1 "*) return 0 ;;
    esac
    return 1
}

all_selected() {
    [ "$(printf '%s\n' "$selected" | wc -w | tr -d ' ')" -eq "$count" ]
}

select_all() {
    selected="$(item_ids | tr '\n' ' ')"
    selected="${selected% }"
}

select_defaults() {
    selected=""
    for default_id in $(item_ids); do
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

        if is_selected "$id"; then
            box="${green}◼${reset}"
        else
            box="${dim}◻${reset}"
        fi

        if [ "$index" -eq "$cursor" ]; then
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
                toggle "$(item_id_at "$cursor")"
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

install_script() {
    script_id="$1"
    script_path="$(item_field "$script_id" 4)"
    script_options="$(item_field "$script_id" 6)"
    script_url="$base_url/$script_path"

    mkdir -p "$bin_dir"

    tmp="$(mktemp)"
    if ! fetch "$script_url" "$tmp"; then
        rm -f "$tmp"
        fail "Could not download $script_url"
    fi

    if ! head -n 1 "$tmp" | grep -q '^#!'; then
        rm -f "$tmp"
        fail "Downloaded file is not a script: $script_url"
    fi

    install -m 0755 "$tmp" "$bin_dir/$script_id"
    rm -f "$tmp"

    printf '%s│%s  %s✓%s %s %s→ %s%s\n' "$dim" "$reset" "$green" "$reset" "$script_id" "$dim" "$(tilde "$bin_dir/$script_id")" "$reset"

    case ",$script_options," in
        *,completion,*)
            mkdir -p "$completion_dir"
            "$bin_dir/$script_id" --completion >"$completion_dir/$script_id"
            printf '%s│%s  %s✓%s %s completion %s→ %s%s\n' "$dim" "$reset" "$green" "$reset" "$script_id" "$dim" "$(tilde "$completion_dir/$script_id")" "$reset"
            ;;
    esac
}

install_selected() {
    printf '%s◇%s  Installing %s\n' "$cyan" "$reset" "$selected"

    for id in $selected; do
        install_script "$id"
    done

    case ":$PATH:" in
        *":$bin_dir:"*) ;;
        *)
            printf '%s│%s  %s!%s %s is not in your PATH\n' "$dim" "$reset" "$yellow" "$reset" "$(tilde "$bin_dir")"
            ;;
    esac

    printf '%s│%s\n' "$dim" "$reset"
    printf '%s└%s  %sDone.%s\n' "$dim" "$reset" "$green" "$reset"
}

list_scripts() {
    printf '%s\n' "$items" | while IFS='|' read -r id label desc rest; do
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
    done

    printf '%s┌%s  %sscripts installer%s\n' "$dim" "$reset" "$bold" "$reset"
    printf '%s│%s\n' "$dim" "$reset"

    if [ -n "$requested" ]; then
        selected="$requested"
    elif [ "$install_all" -eq 1 ]; then
        select_all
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