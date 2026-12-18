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
#
# Transacional: alterações que falham no meio são revertidas (arquivos
# modificados restaurados por backup, arquivos/dirs novos removidos, modos
# restaurados). Backups em /var/backups/void-niri/setup-<timestamp>/.
#
# Variáveis de ambiente (diagnóstico/testes):
#   VOID_NIRI_ROOT=<dir>       aplica operações sob essa raiz (não precisa root)
#   VOID_NIRI_FAILPOINT=<step> força falha após o passo (after-tmp, after-tuigreet,
#                              after-greetd, after-session, after-portals)
# =============================================================================

set -euo pipefail

ROOT="${VOID_NIRI_ROOT:-}"
ROOT="${ROOT%/}"

if [[ "$(id -u)" -ne 0 && -z "$ROOT" ]]; then
    echo "Erro: rode como root (use: sudo ./setup-root-void.sh [usuario])" >&2
    exit 1
fi

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_USER="${1:-${SUDO_USER:-}}"
# /etc/greetd/config.toml (repo) só existe na árvore void-niri; em ~/.config ele não é copiado.
if [[ -f "$REPO_DIR/etc/greetd/config.toml" ]]; then
    GREETD_CONFIG_SRC="$REPO_DIR/etc/greetd/config.toml"
else
    GREETD_CONFIG_SRC=""
fi

BACKUP_DIR="${ROOT}/var/backups/void-niri/setup-$(date +%Y%m%d-%H%M%S)-$$"

# Estado da transação.
CHANGES_MADE=0
CREATED_PATHS=()
CREATED_DIRS=()
SAVED_MODES=()
TMP_FILES=()

rpath() { printf '%s%s' "$ROOT" "$1"; }

mark_change() { CHANGES_MADE=1; }

# Define NEW_TMP (variável global) em vez de imprimir em stdout: chamadas via
# $(...) rodariam em subshell e o registro em TMP_FILES se perderia.
new_tmp() {
    NEW_TMP="$(mktemp)"
    TMP_FILES+=("$NEW_TMP")
}

# Cria diretórios rastreando apenas os que não existiam antes.
tracked_mkdir() {
    local d="$1"
    [[ -d "$d" ]] && return 0
    local parent
    parent="$(dirname -- "$d")"
    if [[ "$parent" != "$d" ]]; then
        tracked_mkdir "$parent"
    fi
    mkdir -- "$d"
    CREATED_DIRS+=("$d")
}

# Copia o estado atual de um arquivo/symlink para o backup, espelhando o path
# relativo à raiz gerenciada ($ROOT).
backup_file() {
    local path="$1"
    [[ -e "$path" || -L "$path" ]] || return 0
    local rel="${path#"$ROOT"}"
    mkdir -p "$BACKUP_DIR$(dirname -- "$rel")"
    cp -a -- "$path" "$BACKUP_DIR$rel"
}

# Normaliza modo octal (ex.: 0644 -> 644) para comparar com `stat -c %a`.
mode_norm() { printf '%o' "$((8#$1))"; }

# Instala um arquivo de forma idempotente (não toca se conteúdo e modo iguais).
install_file() {
    local src="$1" dst="$2" mode="$3"
    local dir
    dir="$(dirname -- "$dst")"
    tracked_mkdir "$dir"

    if [[ -f "$dst" && ! -L "$dst" ]] && cmp -s -- "$src" "$dst" &&
        [[ "$(stat -c '%a' -- "$dst")" == "$(mode_norm "$mode")" ]]; then
        return 0
    fi

    if [[ -e "$dst" || -L "$dst" ]]; then
        backup_file "$dst"
    else
        CREATED_PATHS+=("$dst")
    fi
    mark_change
    install -m "$mode" -- "$src" "$dst"
}

# Escreve conteúdo (stdin) em um arquivo gerenciado, de forma idempotente.
write_managed_file() {
    local dst="$1" mode="$2"
    new_tmp
    cat > "$NEW_TMP"
    install_file "$NEW_TMP" "$dst" "$mode"
    rm -f -- "$NEW_TMP"
}

# Cria/ajusta symlink de forma idempotente.
ensure_symlink() {
    local target="$1" link="$2"
    local dir
    dir="$(dirname -- "$link")"
    tracked_mkdir "$dir"

    if [[ -L "$link" && "$(readlink -- "$link")" == "$target" ]]; then
        return 0
    fi

    if [[ -e "$link" || -L "$link" ]]; then
        backup_file "$link"
    else
        CREATED_PATHS+=("$link")
    fi
    mark_change
    ln -sfn -- "$target" "$link"
}

failpoint() {
    if [[ -n "${VOID_NIRI_FAILPOINT:-}" && "$VOID_NIRI_FAILPOINT" == "$1" ]]; then
        echo "==> falha simulada (VOID_NIRI_FAILPOINT=$1)" >&2
        exit 1
    fi
}

rollback() {
    local rc=$?
    # Rollback não pode abortar no meio por causa de set -e.
    set +e

    local t
    for t in ${TMP_FILES[@]+"${TMP_FILES[@]}"}; do
        rm -f -- "$t" 2> /dev/null || true
    done

    if [[ $rc -ne 0 && $CHANGES_MADE -eq 1 ]]; then
        echo "==> ERRO (rc=$rc): revertendo alterações de sistema (rollback)" >&2

        # 1. Restaura arquivos/symlinks que existiam antes (modificados).
        #    Parênteses são obrigatórios: sem eles o -print0 se aplica só a -type l.
        if [[ -d "$BACKUP_DIR" ]]; then
            local bak rel target
            while IFS= read -r -d '' bak; do
                rel="${bak#"$BACKUP_DIR"}"
                target="${ROOT}${rel}"
                rm -rf -- "$target"
                mkdir -p "$(dirname -- "$target")"
                cp -a -- "$bak" "$target"
                echo "     restaurado: $target" >&2
            done < <(find "$BACKUP_DIR" \( -type f -o -type l \) -print0 | sort -z)
        fi

        # 2. Remove arquivos/symlinks criados nesta execução.
        local p
        for p in ${CREATED_PATHS[@]+"${CREATED_PATHS[@]}"}; do
            if [[ -e "$p" || -L "$p" ]]; then
                rm -f -- "$p"
                echo "     removido (criado na execução): $p" >&2
            fi
        done

        # 3. Remove diretórios criados nesta execução (se vazios), do mais
        #    profundo ao mais raso.
        local i
        for ((i = ${#CREATED_DIRS[@]} - 1; i >= 0; i--)); do
            if rmdir --ignore-fail-on-non-empty -- "${CREATED_DIRS[$i]}" 2> /dev/null; then
                echo "     removido (dir criado): ${CREATED_DIRS[$i]}" >&2
            fi
        done

        # 4. Restaura permissões alteradas (ex.: /tmp).
        local entry path mode
        for entry in ${SAVED_MODES[@]+"${SAVED_MODES[@]}"}; do
            path="${entry%%$'\t'*}"
            mode="${entry#*$'\t'}"
            chmod "$mode" -- "$path" 2> /dev/null || true
            echo "     modo restaurado: $path ($mode)" >&2
        done

        echo "     rollback concluído (backup: $BACKUP_DIR)" >&2
    fi
    exit "$rc"
}
trap rollback EXIT

echo "==> 1/6  /tmp"
TMP_DIR="$(rpath /tmp)"
tracked_mkdir "$TMP_DIR"
tmp_mode="$(stat -c '%a' -- "$TMP_DIR")"
if [[ "$tmp_mode" != "1777" ]]; then
    SAVED_MODES+=("$TMP_DIR"$'\t'"$tmp_mode")
    chmod 1777 -- "$TMP_DIR"
    mark_change
    echo "     ok: /tmp ajustado para 1777 (era $tmp_mode)"
else
    echo "     ok: /tmp já está 1777"
fi
failpoint after-tmp

echo "==> 2/6  tuigreet"
BIN_DIR="$(rpath /usr/local/bin)"
TUIGREET_DST="$BIN_DIR/tuigreet"
if [[ -f "$REPO_DIR/bin/tuigreet" ]]; then
    install_file "$REPO_DIR/bin/tuigreet" "$TUIGREET_DST" 0755
    echo "     instalado a partir de bin/tuigreet"
fi

if command -v tuigreet > /dev/null 2>&1 || [[ -x "$TUIGREET_DST" ]]; then
    echo "     ok: $(command -v tuigreet 2> /dev/null || printf '%s' "$TUIGREET_DST")"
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
failpoint after-tuigreet

echo "==> 3/6  greetd"
GREETD_DIR="$(rpath /etc/greetd)"
GREETD_DST="$GREETD_DIR/config.toml"
tracked_mkdir "$GREETD_DIR"
if [[ -n "$GREETD_CONFIG_SRC" ]]; then
    new_tmp
    tmp_config="$NEW_TMP"
    cp -- "$GREETD_CONFIG_SRC" "$tmp_config"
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
        new_tmp
        greetd_check_log="$NEW_TMP"
        if ! greetd --check-config -c "$tmp_config" > "$greetd_check_log" 2>&1; then
            echo "     ERRO: config do greetd inválida (greetd --check-config). Veja $greetd_check_log" >&2
            exit 1
        fi
        echo "     config validada (greetd --check-config)"
    else
        echo "     AVISO: greetd não instalado; pulando validação de config"
    fi
    install_file "$tmp_config" "$GREETD_DST" 0644
    rm -f -- "$tmp_config"
else
    echo "     config do greetd não encontrada no repo; mantendo a atual."
fi
failpoint after-greetd

echo "==> 4/6  sessão niri com D-Bus"
# Sem isso o compositor sobe sem barramento de sessão e mako/portais/polkit não
# funcionam. dbus-run-session cria um bus dedicado e exporta as variáveis
# para o compositor e todos os filhos.
write_managed_file "$(rpath /usr/share/wayland-sessions/niri.desktop)" 0644 << 'EOF'
[Desktop Entry]
Name=Niri
Comment=Niri (Wayland)
Exec=dbus-run-session -- niri --session
Type=Application
DesktopNames=niri
EOF
# Protege contra sobrescrita por atualização de pacote, se aplicável.
write_managed_file "$(rpath /etc/xbps.d/10-niri-session.conf)" 0644 << 'EOF'
noextract=/usr/share/wayland-sessions/niri.desktop
EOF
failpoint after-session

echo "==> 5/6  portals (xdg-desktop-portal)"
PORTALS_SRC="$REPO_DIR/etc/xdg/xdg-desktop-portal/niri-portals.conf"
if [[ -f "$PORTALS_SRC" ]]; then
    # Validação básica antes de tocar /etc.
    if ! grep -q '^\[preferred\]' "$PORTALS_SRC"; then
        echo "     ERRO: portal config inválida (falta seção [preferred]): $PORTALS_SRC" >&2
        exit 1
    fi
    PORTALS_DST="$(rpath /etc/xdg/xdg-desktop-portal/niri-portals.conf)"
    install_file "$PORTALS_SRC" "$PORTALS_DST" 0644
    echo "     ok: /etc/xdg/xdg-desktop-portal/niri-portals.conf"
else
    echo "     config de portals não encontrada no repo; mantendo a atual."
fi
failpoint after-portals

echo "==> 6/6  serviços runit"
for svc in dbus greetd elogind polkitd NetworkManager; do
    if [[ -d "$(rpath "/etc/sv/$svc")" ]]; then
        ensure_symlink "/etc/sv/$svc" "$(rpath "/var/service/$svc")"
        echo "     ok: $svc"
    else
        echo "     ausente: /etc/sv/$svc (pacote não instalado?)"
    fi
done

echo ""
echo "Pronto. Faça logoff ou reinicie o greetd para entrar na sessão Niri."
