#!/usr/bin/env bash
# Testes de doctor.sh em HOME/raiz falsos (sem root, sem tocar o sistema).
# Uso: bash tests/test_doctor.sh

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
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

assert_contains() {
    if grep -qF -- "$3" "$2"; then ok "$1"; else bad "$1 (missing: $3)"; fi
}

assert_not_contains() {
    if grep -qF -- "$3" "$2"; then bad "$1 (found: $3)"; else ok "$1"; fi
}

TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

STUB="$TMP/stub-bin"
mkdir -p "$STUB"
printf '#!/bin/sh\nexit 0\n' > "$STUB/niri"
printf '#!/bin/sh\nexit 0\n' > "$STUB/waybar"
printf '#!/bin/sh\nexit 0\n' > "$STUB/pactl"
chmod +x "$STUB/niri" "$STUB/waybar" "$STUB/pactl"

MANIFEST="$TMP/deps.tsv"
printf 'niri\tniri\t1\nwaybar\tWaybar\t1\npactl\tpulseaudio-utils\t1\n' > "$MANIFEST"

make_fixture() {
    CASE="$TMP/$1"
    FHOME="$CASE/home"
    FROOT="$CASE/root"
    mkdir -p "$FHOME" "$FROOT/var/service/dbus" "$FROOT/var/service/greetd" \
        "$FROOT/var/service/elogind" "$FROOT/var/service/polkitd" \
        "$FROOT/var/service/NetworkManager" \
        "$FROOT/etc/xdg/xdg-desktop-portal"
    printf '[preferred]\norg.freedesktop.impl.portal.ScreenCast=gnome\n' \
        > "$FROOT/etc/xdg/xdg-desktop-portal/niri-portals.conf"
    mkdir -p "$FHOME/.config"
    cp -a "$REPO/.config/niri" "$FHOME/.config/niri"
    cp -a "$REPO/.config/scripts" "$FHOME/.config/scripts"
    cp -a "$REPO/.config/waybar" "$FHOME/.config/waybar"
    cp -a "$REPO/.bashrc" "$FHOME/.bashrc"
}

run_doctor() {
    HOME="$FHOME" XDG_CONFIG_HOME="$FHOME/.config" \
        VOID_NIRI_ROOT="$FROOT" VOID_NIRI_DEPS_MANIFEST="$MANIFEST" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=/tmp/fake-bus" \
        PATH="$STUB:$PATH" bash "$REPO/doctor.sh"
}

# 1) --help.
if HOME="$TMP" bash "$REPO/doctor.sh" --help > "$TMP/help.txt" 2>&1; then
    ok "--help"
else
    bad "--help"
fi

# 2) Ambiente saudável: sai 0 e reporta ok nas seções principais.
make_fixture ok
if run_doctor > "$TMP/ok.txt" 2>&1; then
    ok "ambiente saudável sai 0"
else
    bad "ambiente saudável sai 0"
    cat "$TMP/ok.txt" >&2
fi
assert_contains "config Niri válida" "$TMP/ok.txt" "config do Niri válida"
assert_contains "serviço dbus habilitado" "$TMP/ok.txt" "serviço dbus: habilitado"
assert_contains "PipeWire responde" "$TMP/ok.txt" "PipeWire/PulseAudio respondendo"
assert_contains "portal configurado" "$TMP/ok.txt" "portal configurado"
assert_contains "configs sincronizadas" "$TMP/ok.txt" "arquivos principais sincronizados"
assert_contains "resumo sem erros" "$TMP/ok.txt" "Resumo: 0 erro(s)"

# 3) Comando obrigatório ausente -> erro e exit != 0.
make_fixture missing-cmd
cp "$MANIFEST" "$TMP/deps-bad.tsv"
printf 'comando-inexistente\tpacote-x\t1\n' >> "$TMP/deps-bad.tsv"
if HOME="$FHOME" XDG_CONFIG_HOME="$FHOME/.config" VOID_NIRI_ROOT="$FROOT" \
    VOID_NIRI_DEPS_MANIFEST="$TMP/deps-bad.tsv" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/tmp/fake-bus" \
    PATH="$STUB:$PATH" bash "$REPO/doctor.sh" > "$TMP/bad-cmd.txt" 2>&1; then
    bad "comando ausente gera exit != 0"
else
    ok "comando ausente gera exit != 0"
fi
assert_contains "erro cita comando ausente" "$TMP/bad-cmd.txt" "comando ausente: comando-inexistente"

# 4) Portal ausente -> erro.
make_fixture no-portal
rm -f "$FROOT/etc/xdg/xdg-desktop-portal/niri-portals.conf"
if run_doctor > "$TMP/no-portal.txt" 2>&1; then
    bad "portal ausente gera exit != 0"
else
    ok "portal ausente gera exit != 0"
fi
assert_contains "erro cita portal ausente" "$TMP/no-portal.txt" "portal do Niri ausente"

# 5) Script de atalho ausente -> erro.
make_fixture no-script
rm -f "$FHOME/.config/scripts/lock.sh"
if run_doctor > "$TMP/no-script.txt" 2>&1; then
    bad "script de atalho ausente gera exit != 0"
else
    ok "script de atalho ausente gera exit != 0"
fi
assert_contains "erro cita script ausente" "$TMP/no-script.txt" "atalho aponta para script ausente"

printf '\n==> %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
