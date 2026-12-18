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
        "$FROOT/etc/greetd" "$FROOT/etc/xdg/xdg-desktop-portal"
    cp "$REPO/etc/greetd/config.toml" "$FROOT/etc/greetd/config.toml"
    cp "$REPO/etc/xdg/xdg-desktop-portal/niri-portals.conf" \
        "$FROOT/etc/xdg/xdg-desktop-portal/niri-portals.conf"
    mkdir -p "$FHOME/.config"
    cp -a "$REPO/.config/niri" "$FHOME/.config/niri"
    cp -a "$REPO/.config/scripts" "$FHOME/.config/scripts"
    cp -a "$REPO/.config/waybar" "$FHOME/.config/waybar"
    cp -a "$REPO/.config/rofi" "$FHOME/.config/rofi"
    cp -a "$REPO/.config/xdg-desktop-portal-wlr" "$FHOME/.config/xdg-desktop-portal-wlr"
    cp -a "$REPO/.config/autostart" "$FHOME/.config/autostart"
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
assert_contains "Waybar JSONC validada" "$TMP/ok.txt" "config da Waybar JSONC válida"
assert_contains "config do Rofi validada" "$TMP/ok.txt" "configurações do Rofi válidas"
assert_contains "config do greetd validada" "$TMP/ok.txt" "config do greetd válida"
assert_contains "portais validados" "$TMP/ok.txt" "config de portais do Niri válida"
assert_contains "scripts com sintaxe válida" "$TMP/ok.txt" "scripts shell com sintaxe válida"
assert_contains "smoke tests passaram" "$TMP/ok.txt" "smoke tests (--help) passaram"
assert_contains "spawns/startups verificados" "$TMP/ok.txt" "atalhos/startup verificados"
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

# 6) Waybar JSONC inválida -> erro.
make_fixture bad-waybar
printf '{"modules-left": [}\n' > "$FHOME/.config/waybar/config.jsonc"
if run_doctor > "$TMP/bad-waybar.txt" 2>&1; then bad "Waybar inválida gera exit != 0"; else ok "Waybar inválida gera exit != 0"; fi
assert_contains "erro cita Waybar" "$TMP/bad-waybar.txt" "Waybar config.jsonc inválida"

# 7) Rofi .rasi inválido -> erro.
make_fixture bad-rofi
printf 'configuration { sem_fechar\n' > "$FHOME/.config/rofi/config.rasi"
if run_doctor > "$TMP/bad-rofi.txt" 2>&1; then bad "Rofi inválido gera exit != 0"; else ok "Rofi inválido gera exit != 0"; fi
assert_contains "erro cita Rofi" "$TMP/bad-rofi.txt" "config do Rofi inválida"

# 8) greetd TOML inválido -> erro.
make_fixture bad-greetd
printf '[default_session]\ncommand = "tuigreet"\n' > "$FROOT/etc/greetd/config.toml"
if run_doctor > "$TMP/bad-greetd.txt" 2>&1; then bad "greetd inválido gera exit != 0"; else ok "greetd inválido gera exit != 0"; fi
assert_contains "erro cita greetd" "$TMP/bad-greetd.txt" "default_session.user ausente"

# 9) Portais sem [preferred] -> erro.
make_fixture bad-portal
printf '[outra]\nchave=valor\n' > "$FROOT/etc/xdg/xdg-desktop-portal/niri-portals.conf"
if run_doctor > "$TMP/bad-portal.txt" 2>&1; then bad "portal inválido gera exit != 0"; else ok "portal inválido gera exit != 0"; fi
assert_contains "erro cita portal sem preferred" "$TMP/bad-portal.txt" "portal sem seção [preferred]"

# 10) Portal wlr com seção ausente -> erro.
make_fixture bad-wlr
printf '[outra]\nchooser_type=dmenu\n' > "$FHOME/.config/xdg-desktop-portal-wlr/config"
if run_doctor > "$TMP/bad-wlr.txt" 2>&1; then bad "portal wlr inválido gera exit != 0"; else ok "portal wlr inválido gera exit != 0"; fi
assert_contains "erro cita seção do portal wlr" "$TMP/bad-wlr.txt" "portal wlr sem seção [screencast]"

# 11) Script com erro de sintaxe -> erro.
make_fixture bad-syntax
printf '\nif then\n' >> "$FHOME/.config/scripts/lock.sh"
if run_doctor > "$TMP/bad-syntax.txt" 2>&1; then bad "script inválido gera exit != 0"; else ok "script inválido gera exit != 0"; fi
assert_contains "erro cita sintaxe do script" "$TMP/bad-syntax.txt" "script com erro de sintaxe"

# 12) Smoke test com falha de execução -> erro.
make_fixture bad-smoke
printf '#!/usr/bin/env bash\nexit 2\n' > "$FHOME/.config/scripts/convert.sh"
chmod +x "$FHOME/.config/scripts/convert.sh"
if run_doctor > "$TMP/bad-smoke.txt" 2>&1; then bad "smoke test falho gera exit != 0"; else ok "smoke test falho gera exit != 0"; fi
assert_contains "erro cita smoke test" "$TMP/bad-smoke.txt" "smoke test falhou"

# 13) Comando shell complexo (atribuição + env) referenciando script ausente.
make_fixture bad-complex
printf '\n    Super+Shift+F12 { spawn-sh "FOO=1 env ~/.config/scripts/nao-existe-complexo.sh --flag"; }\n' \
    >> "$FHOME/.config/niri/config.kdl"
if run_doctor > "$TMP/bad-complex.txt" 2>&1; then bad "spawn complexo ausente gera exit != 0"; else ok "spawn complexo ausente gera exit != 0"; fi
assert_contains "erro cita script complexo ausente" "$TMP/bad-complex.txt" "nao-existe-complexo.sh"

printf '\n==> %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
