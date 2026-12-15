#!/bin/sh
# bootstrap.sh — baixa/atualiza este repo e dispara o instalador
# Uso (usuario normal):  sh bootstrap.sh
# So clonar sem rodar:   sh bootstrap.sh --clone-only

set -eu

REPO_URL="https://github.com/souandresouza/void-niri.git"
DEST="${VOID_NIRI_DIR:-$HOME/void-niri}"
CLONE_ONLY="${1:-}"

if ! command -v git >/dev/null 2>&1; then
    printf '[void] git nao encontrado; instalando...\n'
    if [ "$(id -u)" -eq 0 ]; then
        xbps-install -S git
    else
        sudo xbps-install -S git
    fi
fi

if [ -d "$DEST/.git" ]; then
    printf '[void] atualizando %s\n' "$DEST"
    (cd "$DEST" && git pull --ff-only)
else
    printf '[void] clonando para %s\n' "$DEST"
    git clone "$REPO_URL" "$DEST"
fi

if [ "$CLONE_ONLY" = "--clone-only" ]; then
    printf '[void] clonado. Para instalar: sudo sh %s/install.sh\n' "$DEST"
    exit 0
fi

exec sudo sh "$DEST/install.sh"
