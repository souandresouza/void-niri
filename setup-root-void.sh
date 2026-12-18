#!/usr/bin/env bash
# =============================================================================
# setup-root-void.sh -- ajustes de sistema (root) para a sessão Niri no Void
# =============================================================================
#
# Este passo precisa de root porque escreve em /etc e /usr. O install.sh chama
# este script automaticamente via sudo; rode direto só se quiser.
#
# Uso:
#   sudo ./setup-root-void.sh [usuario]
#
# O que faz (idempotente):
#   1. garante /tmp com permissão 1777
#   2. verifica/instala o tuigreet
#   3. configura o greetd para abrir o Niri via tuigreet
#   4. faz a sessão do niri subir dentro de um D-Bus de sessão
#   5. instala config de portal do Niri (screencast)
#   6. sobe os serviços runit (dbus, greetd, elogind, polkitd, NetworkManager)
# =============================================================================

set -euo pipefail

[[ "$(id -u)" -eq 0 ]] || {
    echo "Erro: rode como root (use: sudo ./setup-root-void.sh [usuario])"
    exit 1
}

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_USER="${1:-${SUDO_USER:-}}"
# /etc/greetd/config.toml (repo) só existe na árvore void-niri; em ~/.config ele não é copiado.
if [[ -f "$REPO_DIR/etc/greetd/config.toml" ]]; then
    GREETD_CONFIG_SRC="$REPO_DIR/etc/greetd/config.toml"
else
    GREETD_CONFIG_SRC=""
fi

BACKUP_DIR="/var/backups/void-niri/setup-$(date +%Y%m%d-%H%M%S)-$$"
CHANGES_MADE=0

backup_file() {
    local path="$1"
    [[ -e "$path" || -L "$path" ]] || return 0
    mkdir -p "$BACKUP_DIR$(dirname "$path")"
    cp -a "$path" "$BACKUP_DIR$path"
}

rollback() {
    local rc=$?
    if [[ $rc -ne 0 && $CHANGES_MADE -eq 1 && -d "$BACKUP_DIR" ]]; then
        echo "==> ERRO: revertendo alterações de sistema (rollback)" >&2
        # Restaura arquivos copiados.
        while IFS= read -r -d '' bak; do
            local target="${bak#"$BACKUP_DIR"}"
            mkdir -p "$(dirname "$target")"
            cp -a "$bak" "$target"
            echo "     restaurado: $target" >&2
        done < <(find "$BACKUP_DIR" -type f -o -type l -print0 | sort -z)
        echo "     rollback concluído (backup: $BACKUP_DIR)" >&2
    fi
    exit "$rc"
}
trap rollback EXIT

mark_change() { CHANGES_MADE=1; }

echo "==> 1/6  /tmp"
chmod 1777 /tmp

echo "==> 2/6  tuigreet"
mkdir -p /usr/local/bin
if [[ -f "$REPO_DIR/bin/tuigreet" ]]; then
    backup_file /usr/local/bin/tuigreet
    mark_change
    install -m 0755 "$REPO_DIR/bin/tuigreet" /usr/local/bin/tuigreet
    echo "     instalado a partir de bin/tuigreet"
fi

if command -v tuigreet > /dev/null 2>&1; then
    echo "     ok: $(command -v tuigreet)"
else
    cat >&2 << 'EOF'
     ERRO: tuigreet não encontrado.
     Instale pelo gerenciador de pacotes (recomendado):
       sudo xbps-install -S greetd tuigreet
     Ou coloque um binário verificado em ./bin/tuigreet e rode este script novamente.
     Releases oficiais: https://github.com/apognu/tuigreet/releases
EOF
    exit 1
fi

echo "==> 3/6  greetd"
mkdir -p /etc/greetd
if [[ -n "$GREETD_CONFIG_SRC" ]]; then
    tmp_config="$(mktemp)"
    cp "$GREETD_CONFIG_SRC" "$tmp_config"
    # Personaliza o autologin inicial (evita usuário hardcoded do repo).
    # Só mexe se houver um bloco initial_session ativo; não ativa autologin por padrão.
    if grep -q '^user = "andre"$' "$tmp_config"; then
        if [[ -n "$TARGET_USER" && "$TARGET_USER" != "root" ]] && id "$TARGET_USER" > /dev/null 2>&1; then
            sed -i "s/^user = \"andre\"$/user = \"${TARGET_USER}\"/" "$tmp_config"
            echo "     initial_session user: $TARGET_USER"
        else
            # Sem usuário alvo confiável: remove o autologin legado para não apontar para "andre".
            sed -i '/^\[initial_session\]$/,/^user = "andre"$/d' "$tmp_config"
            echo "     initial_session legado removido (passe o usuário: sudo ./setup-root-void.sh <usuario>)"
        fi
    elif grep -q '^\[initial_session\]$' "$tmp_config"; then
        echo "     initial_session mantido (já configurado)"
    else
        echo "     sem autologin inicial (opcional: descomente em /etc/greetd/config.toml)"
    fi
    # Valida antes de tocar /etc.
    if command -v greetd > /dev/null 2>&1; then
        if ! greetd --check-config -c "$tmp_config" > /tmp/void-niri-greetd-check.log 2>&1; then
            echo "     ERRO: config do greetd inválida (greetd --check-config). Veja /tmp/void-niri-greetd-check.log" >&2
            rm -f "$tmp_config"
            exit 1
        fi
        echo "     config validada (greetd --check-config)"
    else
        echo "     AVISO: greetd não instalado; pulando validação de config"
    fi
    backup_file /etc/greetd/config.toml
    mark_change
    install -m 0644 "$tmp_config" /etc/greetd/config.toml
    rm -f "$tmp_config"
else
    echo "     config do greetd não encontrada no repo; mantendo a atual."
fi

echo "==> 4/6  sessão niri com D-Bus"
# Sem isso o compositor sobe sem barramento de sessão e mako/portais/polkit não
# funcionam. dbus-run-session cria um bus dedicado e exporta as variáveis
# para o compositor e todos os filhos.
mkdir -p /usr/share/wayland-sessions
backup_file /usr/share/wayland-sessions/niri.desktop
mark_change
cat > /usr/share/wayland-sessions/niri.desktop << 'EOF'
[Desktop Entry]
Name=Niri
Comment=Niri (Wayland)
Exec=dbus-run-session -- niri --session
Type=Application
DesktopNames=niri
EOF
# Protege contra sobrescrita por atualização de pacote, se aplicável.
mkdir -p /etc/xbps.d
backup_file /etc/xbps.d/10-niri-session.conf
mark_change
printf 'noextract=/usr/share/wayland-sessions/niri.desktop\n' \
    > /etc/xbps.d/10-niri-session.conf

echo "==> 5/6  portals (xdg-desktop-portal)"
PORTALS_SRC="$REPO_DIR/etc/xdg/xdg-desktop-portal/niri-portals.conf"
if [[ -f "$PORTALS_SRC" ]]; then
    # Validação básica antes de tocar /etc.
    if ! grep -q '^\[preferred\]' "$PORTALS_SRC"; then
        echo "     ERRO: portal config inválida (falta seção [preferred]): $PORTALS_SRC" >&2
        exit 1
    fi
    mkdir -p /etc/xdg/xdg-desktop-portal
    backup_file /etc/xdg/xdg-desktop-portal/niri-portals.conf
    mark_change
    install -m 0644 "$PORTALS_SRC" /etc/xdg/xdg-desktop-portal/niri-portals.conf
    echo "     ok: /etc/xdg/xdg-desktop-portal/niri-portals.conf"
else
    echo "     config de portals não encontrada no repo; mantendo a atual."
fi

echo "==> 6/6  serviços runit"
mkdir -p /var/service
for svc in dbus greetd elogind polkitd NetworkManager; do
    if [[ -d "/etc/sv/$svc" ]]; then
        ln -sfn "/etc/sv/$svc" "/var/service/$svc"
        echo "     ok: $svc"
    else
        echo "     ausente: /etc/sv/$svc (pacote não instalado?)"
    fi
done

echo ""
echo "Pronto. Faça logoff ou reinicie o greetd para entrar na sessão Niri."
