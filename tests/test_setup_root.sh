#!/usr/bin/env bash
# Testes de setup-root-void.sh usando VOID_NIRI_ROOT e VOID_NIRI_FAILPOINT.
# Não requer root nem altera o sistema: tudo acontece sob um diretório temporário.
# Uso: bash tests/test_setup_root.sh

set -uo pipefail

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
    if [[ -e "$2" || -L "$2" ]]; then ok "$1"; else bad "$1 (missing: $2)"; fi
}

assert_not_exists() {
    if [[ ! -e "$2" && ! -L "$2" ]]; then ok "$1"; else bad "$1 (should not exist: $2)"; fi
}

assert_eq() {
    if [[ "$2" == "$3" ]]; then ok "$1"; else bad "$1 (got='$2' want='$3')"; fi
}

TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

# Stubs para as checagens de comando do script.
STUB="$TMP/stub-bin"
mkdir -p "$STUB"
printf '#!/bin/sh\nexit 0\n' > "$STUB/tuigreet"
printf '#!/bin/sh\nexit 0\n' > "$STUB/greetd"
chmod +x "$STUB/tuigreet" "$STUB/greetd"

run_setup() {
    local root="$1"
    shift
    PATH="$STUB:$PATH" VOID_NIRI_ROOT="$root" "$@" bash "$ROOT/setup-root-void.sh" > /dev/null 2>&1
}

# 1) Falha após /tmp: restaura modo anterior e preserva conteúdo.
R1="$TMP/r1"
mkdir -p "$R1/tmp"
printf 'marker\n' > "$R1/tmp/keep"
chmod 0700 "$R1/tmp"
if PATH="$STUB:$PATH" VOID_NIRI_ROOT="$R1" VOID_NIRI_FAILPOINT=after-tmp \
    bash "$ROOT/setup-root-void.sh" > /dev/null 2>&1; then
    bad "rollback after-tmp deve falhar"
else
    ok "rollback after-tmp retorna erro"
fi
assert_eq "after-tmp restaura modo de /tmp" "$(stat -c '%a' "$R1/tmp")" "700"
assert_exists "after-tmp preserva arquivo em /tmp" "$R1/tmp/keep"

# 2) Falha após greetd: restaura arquivo existente (backup de arquivo regular)
#    e remove a árvore criada; valida que -print0 restaura arquivos regulares.
R2="$TMP/r2"
mkdir -p "$R2/etc/greetd"
printf 'config-antiga\n' > "$R2/etc/greetd/config.toml"
if PATH="$STUB:$PATH" VOID_NIRI_ROOT="$R2" VOID_NIRI_FAILPOINT=after-greetd \
    bash "$ROOT/setup-root-void.sh" > /dev/null 2>&1; then
    bad "rollback after-greetd deve falhar"
else
    ok "rollback after-greetd retorna erro"
fi
assert_eq "after-greetd restaura config anterior" \
    "$(cat "$R2/etc/greetd/config.toml" 2> /dev/null)" "config-antiga"
assert_not_exists "after-greetd remove /usr criado" "$R2/usr"
assert_exists "after-greetd mantém backup" "$R2/var/backups/void-niri"

# 3) Falha após portals: remove sessão niri/portal criados e restaura greetd.
R3="$TMP/r3"
mkdir -p "$R3/etc/greetd"
printf 'config-antiga\n' > "$R3/etc/greetd/config.toml"
if PATH="$STUB:$PATH" VOID_NIRI_ROOT="$R3" VOID_NIRI_FAILPOINT=after-portals \
    bash "$ROOT/setup-root-void.sh" > /dev/null 2>&1; then
    bad "rollback after-portals deve falhar"
else
    ok "rollback after-portals retorna erro"
fi
assert_not_exists "after-portals remove niri.desktop" "$R3/usr/share/wayland-sessions/niri.desktop"
assert_not_exists "after-portals remove conf xbps" "$R3/etc/xbps.d/10-niri-session.conf"
assert_not_exists "after-portals remove portal" \
    "$R3/etc/xdg/xdg-desktop-portal/niri-portals.conf"
assert_eq "after-portals restaura greetd" \
    "$(cat "$R3/etc/greetd/config.toml" 2> /dev/null)" "config-antiga"

# 4) Execução completa e idempotência: segunda execução não altera nada.
R4="$TMP/r4"
mkdir -p "$R4/etc/sv/dbus" "$R4/etc/sv/greetd"
PATH="$STUB:$PATH" VOID_NIRI_ROOT="$R4" bash "$ROOT/setup-root-void.sh" > /dev/null 2>&1
rc1=$?
assert_eq "execução completa rc=0" "$rc1" "0"
assert_exists "session desktop criado" "$R4/usr/share/wayland-sessions/niri.desktop"
assert_exists "portal criado" "$R4/etc/xdg/xdg-desktop-portal/niri-portals.conf"
assert_eq "symlink do serviço dbus" "$(readlink "$R4/var/service/dbus" 2> /dev/null)" "/etc/sv/dbus"
assert_eq "modo de /tmp" "$(stat -c '%a' "$R4/tmp")" "1777"

snap_before="$(find "$R4" -printf '%p|%y|%m|%s|%T@|%l\n' 2> /dev/null | sort)"
rc2=0
PATH="$STUB:$PATH" VOID_NIRI_ROOT="$R4" bash "$ROOT/setup-root-void.sh" > /dev/null 2>&1 || rc2=$?
assert_eq "segunda execução rc=0" "$rc2" "0"
snap_after="$(find "$R4" -printf '%p|%y|%m|%s|%T@|%l\n' 2> /dev/null | sort)"
if [[ "$snap_before" == "$snap_after" ]]; then
    ok "setup-root é idempotente (segunda execução sem alterações)"
else
    bad "setup-root não idempotente"
fi

printf '\n==> %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
