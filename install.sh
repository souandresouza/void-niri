#!/bin/sh
# install.sh — orquestrador: copia referencias para o home e roda ajustes de sistema
# Uso:  sudo sh install.sh [usuario]

set -eu

die() { printf '[void] ERRO: %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "rode como root: sudo sh $0"

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)

TARGET_USER="${1:-${SUDO_USER:-}}"
if [ -z "$TARGET_USER" ] || [ "$TARGET_USER" = "root" ]; then
    TARGET_USER=$(awk -F: '$3>=1000 && $3<65534 && $7 !~ /nologin|false/ {print $1; exit}' /etc/passwd || true)
fi
[ -n "$TARGET_USER" ] || die "usuario nao detectado; passe: sudo sh $0 seuuser"
id "$TARGET_USER" >/dev/null 2>&1 || die "usuario '$TARGET_USER' nao existe"

USER_HOME=$(getent passwd "$TARGET_USER" | cut -d: -f6)
[ -n "$USER_HOME" ] || die "home de '$TARGET_USER' nao encontrado"

printf '[void] copiando arquivos de referencia para %s\n' "$USER_HOME"
for f in void_install_pkgs.txt void_install_guide.md; do
    if [ -f "$SCRIPT_DIR/$f" ]; then
        cp -f "$SCRIPT_DIR/$f" "$USER_HOME/$f"
        chown "$TARGET_USER" "$USER_HOME/$f"
    fi
done

exec bash "$SCRIPT_DIR/setup-root-void.sh" "$TARGET_USER"
