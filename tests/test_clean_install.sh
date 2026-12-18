#!/usr/bin/env bash
set -euo pipefail

# Teste de instalação em ambiente limpo.
# Simula um HOME/XDG vazio e valida o fluxo do deploy.sh (push, prune,
# dry-run e semeadura de defaults) sem tocar no ambiente real.
#
# Requer: bash, rsync, coreutils, findutils, grep.
# Uso: bash tests/test_clean_install.sh

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0
FAIL=0

ok() {
    PASS=$((PASS + 1))
    printf '[PASS] %s\n' "$1"
}
bad() {
    FAIL=$((FAIL + 1))
    printf '[FAIL] %s\n' "$1" >&2
}

assert_exists() {
    local name="$1" path="$2"
    if [[ -e "$path" ]]; then ok "$name"; else bad "$name (missing: $path)"; fi
}

assert_not_exists() {
    local name="$1" path="$2"
    if [[ ! -e "$path" ]]; then ok "$name"; else bad "$name (should not exist: $path)"; fi
}

assert_eq() {
    local name="$1" got="$2" want="$3"
    if [[ "$got" == "$want" ]]; then ok "$name"; else bad "$name (got='$got' want='$want')"; fi
}

TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

HOME_DIR="$TMP/home"
CONFIG="$HOME_DIR/.config"
CACHE="$HOME_DIR/.cache"
mkdir -p "$HOME_DIR"

run_deploy() {
    (cd "$ROOT" && HOME="$HOME_DIR" XDG_CONFIG_HOME="$CONFIG" XDG_CACHE_HOME="$CACHE" bash ./deploy.sh "$@")
}

# 1) Instalação em HOME vazio.
out="$(run_deploy 2>&1)" || {
    bad "deploy em HOME vazio"
    printf '%s\n' "$out" >&2
}

assert_exists "config do niri instalada" "$CONFIG/niri/config.kdl"
assert_exists "scripts instalados" "$CONFIG/scripts/lock.sh"
assert_exists "scripts/colors instalados" "$CONFIG/scripts/colors/waybar-colors.sh"
assert_exists "waybar instalada" "$CONFIG/waybar/config.jsonc"
assert_exists ".bashrc instalado" "$HOME_DIR/.bashrc"
assert_exists "mimeapps.list instalado" "$CONFIG/mimeapps.list"

# Defaults semeados quando não há paleta gerada.
assert_exists "default waybar semeado" "$CONFIG/waybar/colors-waybar.css"
assert_exists "default mako semeado" "$CONFIG/mako/config"
assert_exists "default swaylock semeado" "$CONFIG/swaylock/config"

# 2) Segundo deploy sem mudanças é idempotente: não altera arquivos nem cria backups.
backups="$CACHE/void-niri/backups"
run_deploy > /dev/null 2>&1 || bad "segundo deploy"
snap_before="$(find "$CONFIG" "$HOME_DIR/.bashrc" -printf '%p|%y|%m|%s|%T@\n' 2> /dev/null | sort)"
bak_snap_before="$(find "$backups" -printf '%p|%y|%s|%T@\n' 2> /dev/null | sort)"
run_deploy > /dev/null 2>&1 || bad "terceiro deploy"
snap_after="$(find "$CONFIG" "$HOME_DIR/.bashrc" -printf '%p|%y|%m|%s|%T@\n' 2> /dev/null | sort)"
bak_snap_after="$(find "$backups" -printf '%p|%y|%s|%T@\n' 2> /dev/null | sort)"
if [[ "$snap_before" == "$snap_after" ]]; then
    ok "deploy repetido é idempotente (sem alterações)"
else
    bad "deploy repetido é idempotente (sem alterações)"
fi
if [[ "$bak_snap_before" == "$bak_snap_after" ]]; then
    ok "deploy sem mudanças não cria novos backups"
else
    bad "deploy sem mudanças não cria novos backups"
fi

# 3) Mudança local gera backup com o conteúdo antigo e é sobrescrita pelo repo.
printf '\n# alteracao-local\n' >> "$CONFIG/niri/config.kdl"
run_deploy > /dev/null 2>&1 || bad "deploy com mudança local"
if [[ "$(tail -1 "$CONFIG/niri/config.kdl")" != "# alteracao-local" ]] &&
    ! grep -q 'alteracao-local' "$CONFIG/niri/config.kdl"; then
    ok "deploy sobrescreve alteração local"
else
    bad "deploy sobrescreve alteração local"
fi
bak="$(find "$backups" -type f -path '*/niri/config.kdl' -print -quit 2> /dev/null)"
if [[ -n "$bak" ]] && grep -q 'alteracao-local' "$bak"; then
    ok "backup preserva conteúdo anterior"
else
    bad "backup preserva conteúdo anterior"
fi

# 3) --prune remove arquivo que não existe no repo.
printf 'extra\n' > "$CONFIG/niri/extra-clean-test.txt"
run_deploy --prune > /dev/null 2>&1 || bad "deploy --prune"
assert_not_exists "--prune remove arquivo extra" "$CONFIG/niri/extra-clean-test.txt"

# 4) --dry-run em HOME novo não cria nada.
DRY_HOME="$TMP/dry"
mkdir -p "$DRY_HOME"
(
    cd "$ROOT" &&
        HOME="$DRY_HOME" XDG_CONFIG_HOME="$DRY_HOME/.config" \
            XDG_CACHE_HOME="$DRY_HOME/.cache" bash ./deploy.sh --dry-run
) > /dev/null 2>&1 || bad "deploy --dry-run"
assert_not_exists "--dry-run não cria ~/.config" "$DRY_HOME/.config"
assert_not_exists "--dry-run não cria backups" "$DRY_HOME/.cache"

# 5) Sintaxe de todos os scripts (sem depender do ambiente gráfico).
if (cd "$ROOT" && ./check.sh > /dev/null 2>&1); then
    ok "check.sh (sintaxe) no ambiente limpo"
else
    bad "check.sh (sintaxe) no ambiente limpo"
fi

printf '\n==> %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
