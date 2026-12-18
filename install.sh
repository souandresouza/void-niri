#!/bin/sh
# install.sh — orquestrador de instalação/ajustes do void-niri
# Uso:
#   sudo sh install.sh [--pkgs] [--deploy] [--system] [--all] [usuario]
#   sudo sh install.sh --help
#
# Padrão (sem flags): aplica ajustes de sistema (setup-root-void.sh).
# --pkgs   instala pacotes de void_install_pkgs.txt (xbps-install)
# --deploy aplica dotfiles para o usuário (deploy.sh)
# --system aplica ajustes de sistema (greetd/dbus/runit) [padrão]
# --all    pkgs + deploy + system

set -eu

die() {
    printf '[void] ERRO: %s\n' "$*" >&2
    exit 1
}
log() { printf '[void] %s\n' "$*"; }

usage() {
    sed -n '2,12p' "$0"
    exit 0
}

[ "$(id -u)" -eq 0 ] || die "rode como root: sudo sh $0 [--all] [usuario]"

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)

DO_PKGS=0
DO_DEPLOY=0
DO_SYSTEM=0
EXPLICIT=0
TARGET_USER=""

for arg in "$@"; do
    case "$arg" in
        --pkgs)
            DO_PKGS=1
            EXPLICIT=1
            ;;
        --deploy)
            DO_DEPLOY=1
            EXPLICIT=1
            ;;
        --system)
            DO_SYSTEM=1
            EXPLICIT=1
            ;;
        --all)
            DO_PKGS=1
            DO_DEPLOY=1
            DO_SYSTEM=1
            EXPLICIT=1
            ;;
        --help | -h) usage ;;
        --*) die "opção desconhecida: $arg" ;;
        *) TARGET_USER="$arg" ;;
    esac
done

if [ "$EXPLICIT" -eq 0 ]; then
    DO_SYSTEM=1
fi

if [ -z "$TARGET_USER" ]; then
    TARGET_USER="${SUDO_USER:-}"
fi
if [ -z "$TARGET_USER" ] || [ "$TARGET_USER" = "root" ]; then
    TARGET_USER=$(awk -F: '$3>=1000 && $3<65534 && $7 !~ /nologin|false/ {print $1; exit}' /etc/passwd || true)
fi
[ -n "$TARGET_USER" ] || die "usuario nao detectado; passe: sudo sh $0 [opcoes] seuuser"
id "$TARGET_USER" > /dev/null 2>&1 || die "usuario '$TARGET_USER' nao existe"

USER_HOME=$(getent passwd "$TARGET_USER" | cut -d: -f6)
[ -n "$USER_HOME" ] || die "home de '$TARGET_USER' nao encontrado"

log "usuario alvo: $TARGET_USER ($USER_HOME)"

# Copia referências para o home do usuário.
for f in void_install_pkgs.txt void_install_guide.md; do
    if [ -f "$SCRIPT_DIR/$f" ]; then
        cp -f "$SCRIPT_DIR/$f" "$USER_HOME/$f"
        chown "$TARGET_USER":"$(id -gn "$TARGET_USER")" "$USER_HOME/$f"
    fi
done

if [ "$DO_PKGS" -eq 1 ]; then
    PKGS_FILE="$SCRIPT_DIR/void_install_pkgs.txt"
    [ -f "$PKGS_FILE" ] || die "lista de pacotes não encontrada: $PKGS_FILE"
    command -v xbps-install > /dev/null 2>&1 || die "xbps-install não encontrado (este passo requer Void Linux)"
    log "instalando pacotes de $PKGS_FILE"
    # shellcheck disable=SC2046
    xbps-install -Suy $(grep -vE '^\s*(#|$)' "$PKGS_FILE")
fi

if [ "$DO_DEPLOY" -eq 1 ]; then
    [ -x "$SCRIPT_DIR/deploy.sh" ] || die "deploy.sh não encontrado/executável em $SCRIPT_DIR"
    log "aplicando dotfiles para $TARGET_USER (deploy.sh)"
    # Roda como usuário alvo para que ~/.config e backups apontem para o home correto.
    if command -v runuser > /dev/null 2>&1; then
        runuser -u "$TARGET_USER" -- env HOME="$USER_HOME" bash "$SCRIPT_DIR/deploy.sh"
    else
        su - "$TARGET_USER" -c "bash '$SCRIPT_DIR/deploy.sh'"
    fi
fi

if [ "$DO_SYSTEM" -eq 1 ]; then
    log "aplicando ajustes de sistema (setup-root-void.sh)"
    bash "$SCRIPT_DIR/setup-root-void.sh" "$TARGET_USER"
fi

log "concluído."
