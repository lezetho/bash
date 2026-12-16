#!/bin/sh
set -eu

repo_url="https://pkg.cloudflare.com"
release_url="https://github.com/cloudflare/cloudflared/releases/latest/download"
tmp=""

fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

cleanup() {
    [ -z "$tmp" ] || rm -f "$tmp"
}

fetch() {
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL "$1" -o "$2"
    elif command -v wget >/dev/null 2>&1; then
        wget -qO "$2" "$1"
    else
        fail "curl or wget is required"
    fi
}

install_apt() {
    fetch "$repo_url/cloudflare-main.gpg" "$tmp"
    mkdir -p /usr/share/keyrings /etc/apt/sources.list.d
    install -m 0644 "$tmp" /usr/share/keyrings/cloudflare-main.gpg
    printf 'deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] %s/cloudflared any main\n' "$repo_url" >"$tmp"
    install -m 0644 "$tmp" /etc/apt/sources.list.d/cloudflared.list
    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y cloudflared
}

install_rpm() {
    fetch "$repo_url/cloudflared.repo" "$tmp"
    mkdir -p /etc/yum.repos.d
    install -m 0644 "$tmp" /etc/yum.repos.d/cloudflared.repo
    "$1" install -y cloudflared
}

install_binary() {
    case "$(uname -m)" in
        x86_64|amd64) arch="amd64" ;;
        aarch64|arm64) arch="arm64" ;;
        armv6l|armv7l) arch="arm" ;;
        i386|i686) arch="386" ;;
        *) fail "Unsupported architecture: $(uname -m)" ;;
    esac

    fetch "$release_url/cloudflared-linux-$arch" "$tmp"
    mkdir -p /usr/local/bin
    install -m 0755 "$tmp" /usr/local/bin/cloudflared
}

main() {
    [ "$(id -u)" -eq 0 ] || fail "cloudflared.sh must be run with sudo"
    [ "$(uname -s)" = "Linux" ] || fail "Only Linux is supported"

    trap cleanup EXIT
    trap 'exit 130' INT TERM
    tmp="$(mktemp)"

    if command -v apt-get >/dev/null 2>&1; then
        install_apt
    elif command -v dnf >/dev/null 2>&1; then
        install_rpm dnf
    elif command -v yum >/dev/null 2>&1; then
        install_rpm yum
    elif command -v pacman >/dev/null 2>&1; then
        pacman -S --needed --noconfirm cloudflared
    else
        install_binary
    fi

    PATH="$PATH:/usr/local/bin" cloudflared --version
}

main "$@"