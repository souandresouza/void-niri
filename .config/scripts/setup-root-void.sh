#!/usr/bin/env bash
# Cópia de referência do setup de root; prefira o `setup-root-void.sh` da raiz do repo.
# setup-root-void.sh -- ajustes de sistema (root) para a sessão Niri no Void
# =============================================================================
#
# Este passo precisa de root porque escreve em /etc e /usr. O install.sh (de
# usuário) chama este script automaticamente via sudo; rode direto só se quiser.
#
# O que faz (idempotente):
#   1. garante /tmp com permissão 1777
#   2. instala o binário do tuigreet em /usr/local/bin (não há pacote no Void)
#   3. configura o greetd para abrir o Niri via tuigreet
#   4. faz a sessão do niri subir dentro de um D-Bus de sessão
#   5. sobe os serviços runit (dbus, greetd, elogind, polkitd, NetworkManager)
# =============================================================================

set -euo pipefail

[[ "$(id -u)" -eq 0 ]] || { echo "Erro: rode como root (use: sudo ./setup-root-void.sh)"; exit 1; }

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# /etc/greetd/config.toml (repo) só existe na árvore void-niri; em ~/.config ele não é copiado.
if [[ -f "$REPO_DIR/etc/greetd/config.toml" ]]; then
    GREETD_CONFIG_SRC="$REPO_DIR/etc/greetd/config.toml"
else
    GREETD_CONFIG_SRC=""
fi

echo "==> 1/5  /tmp"
chmod 1777 /tmp

echo "==> 2/5  tuigreet (/usr/local/bin)"
mkdir -p /usr/local/bin
if [[ -f "$REPO_DIR/bin/tuigreet" ]]; then
    install -m 0755 "$REPO_DIR/bin/tuigreet" /usr/local/bin/tuigreet
else
    echo "     bin/tuigreet não encontrado no repo; mantendo o instalado (se houver)."
fi
[[ -x /usr/local/bin/tuigreet ]] || echo "     AVISO: /usr/local/bin/tuigreet ausente."

echo "==> 3/5  greetd"
if [[ -n "$GREETD_CONFIG_SRC" ]]; then
    mkdir -p /etc/greetd
    install -m 0644 "$GREETD_CONFIG_SRC" /etc/greetd/config.toml
else
    echo "     config do greetd não encontrada no repo; mantendo a atual."
fi

echo "==> 4/5  sessão niri com D-Bus"
# Sem isso o compositor sobe sem barramento de sessão e mako/portais/polkit não
# funcionam. dbus-run-session cria um bus dedicado e exporta as variáveis
# para o compositor e todos os filhos.
mkdir -p /usr/share/wayland-sessions
cat > /usr/share/wayland-sessions/niri.desktop <<'EOF'
[Desktop Entry]
Name=Niri
Comment=Niri (Wayland)
Exec=dbus-run-session -- niri --session
Type=Application
DesktopNames=niri
EOF
# Protege contra sobrescrita por atualização de pacote, se aplicável.
mkdir -p /etc/xbps.d
printf 'noextract=/usr/share/wayland-sessions/niri.desktop\n' \
    > /etc/xbps.d/10-niri-session.conf

echo "==> 5/5  serviços runit"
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
