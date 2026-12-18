#!/bin/sh
# bootstrap.sh — baixa/atualiza este repo e dispara o instalador
# Uso (usuario normal):  sh bootstrap.sh
# So clonar sem rodar:   sh bootstrap.sh --clone-only
#
# ATENCAO: sem --clone-only este script atualiza o repo local e executa
# install.sh como root (sudo). Revise os scripts antes de rodar como root:
#   sh bootstrap.sh --clone-only
#   less "$HOME/void-niri/install.sh" "$HOME/void-niri/setup-root-void.sh"
#   sudo sh "$HOME/void-niri/install.sh"

set -eu

REPO_URL="https://github.com/souandresouza/void-niri.git"
DEST="${VOID_NIRI_DIR:-$HOME/void-niri}"
CLONE_ONLY="${1:-}"

if ! command -v git > /dev/null 2>&1; then
    printf '[void] git nao encontrado; instalando...\n'
    if [ "$(id -u)" -eq 0 ]; then
        xbps-install -S git
    else
        sudo xbps-install -S git
    fi
fi

if [ -d "$DEST/.git" ]; then
    printf '[void] atualizando %s\n' "$DEST"
    if ! (cd "$DEST" && git pull --ff-only); then
        printf '[void] ERRO: nao foi possivel atualizar (git pull --ff-only).\n' >&2
        printf '[void] Verifique se ha alteracoes locais em %s e resolva antes de continuar.\n' "$DEST" >&2
        exit 1
    fi
else
    printf '[void] clonando para %s\n' "$DEST"
    git clone "$REPO_URL" "$DEST"
fi

if [ "$CLONE_ONLY" = "--clone-only" ]; then
    printf '[void] clonado. Revise e depois instale:\n'
    printf '  sudo sh %s/install.sh\n' "$DEST"
    exit 0
fi

printf '[void] AVISO: o instalador sera executado como root (sudo).\n'
printf '[void] Para revisar antes, cancele e use: sh bootstrap.sh --clone-only\n'
exec sudo sh "$DEST/install.sh"
