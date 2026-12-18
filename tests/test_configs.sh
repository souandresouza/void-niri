#!/usr/bin/env bash
# Testes de validate-configs.sh em fixtures copiadas do repositório.
# Uso: bash tests/test_configs.sh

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

TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

make_fixture() {
    CASE="$TMP/$1"
    FHOME="$CASE/home"
    FETC="$CASE/etc"
    mkdir -p "$FHOME/.config"
    cp -a "$REPO/.config/niri" "$FHOME/.config/niri"
    cp -a "$REPO/.config/scripts" "$FHOME/.config/scripts"
    cp -a "$REPO/.config/waybar" "$FHOME/.config/waybar"
    cp -a "$REPO/.config/rofi" "$FHOME/.config/rofi"
    cp -a "$REPO/.config/xdg-desktop-portal-wlr" "$FHOME/.config/xdg-desktop-portal-wlr"
    cp -a "$REPO/.config/autostart" "$FHOME/.config/autostart"
    cp -a "$REPO/etc" "$FETC"
}

run_validate() {
    bash "$REPO/validate-configs.sh" \
        --config-dir "$FHOME/.config" --etc-dir "$FETC" --home "$FHOME"
}

# 1) --help e opções inválidas.
if bash "$REPO/validate-configs.sh" --help > "$TMP/help.txt" 2>&1; then
    ok "--help"
else
    bad "--help"
fi
assert_contains "--help cita --installed" "$TMP/help.txt" "--installed"

if bash "$REPO/validate-configs.sh" --opcao-invalida > /dev/null 2>&1; then
    bad "opção inválida falha"
else
    ok "opção inválida falha"
fi

if bash "$REPO/validate-configs.sh" --config-dir > /dev/null 2>&1; then
    bad "--config-dir sem valor falha"
else
    ok "--config-dir sem valor falha"
fi

# 2) Fixture válida copiada do repositório.
make_fixture ok
if run_validate > "$TMP/ok.txt" 2>&1; then
    ok "configs válidas saem 0"
else
    bad "configs válidas saem 0"
    cat "$TMP/ok.txt" >&2
fi
assert_contains "valida Waybar" "$TMP/ok.txt" "config da Waybar JSONC válida"
assert_contains "valida CSS da Waybar" "$TMP/ok.txt" "estilo da Waybar válido"
assert_contains "valida Rofi" "$TMP/ok.txt" "configurações do Rofi válidas"
assert_contains "valida greetd" "$TMP/ok.txt" "config do greetd válida"
assert_contains "valida portais Niri" "$TMP/ok.txt" "config de portais do Niri válida"
assert_contains "valida portal wlr" "$TMP/ok.txt" "config do portal xdg-desktop-portal-wlr válida"
assert_contains "valida autostart" "$TMP/ok.txt" "arquivos de autostart válidos"
assert_contains "valida sintaxe dos scripts" "$TMP/ok.txt" "scripts shell com sintaxe válida"
assert_contains "smoke tests --help" "$TMP/ok.txt" "smoke tests (--help) passaram"
assert_contains "valida spawns do config.kdl" "$TMP/ok.txt" "atalhos/startup verificados"
assert_contains "resumo sem erros" "$TMP/ok.txt" "Resumo: 0 erro(s)"

# 3) Waybar JSONC inválida.
make_fixture bad-waybar
printf '{"modules-left": [}\n' > "$FHOME/.config/waybar/config.jsonc"
if run_validate > "$TMP/bad-waybar.txt" 2>&1; then bad "Waybar inválida falha"; else ok "Waybar inválida falha"; fi
assert_contains "erro de Waybar JSONC" "$TMP/bad-waybar.txt" "Waybar config.jsonc inválida"

# 4) Waybar com módulo custom sem bloco correspondente.
make_fixture bad-waybar-ref
printf '{"modules-left": ["custom/nao-existe"]}\n' > "$FHOME/.config/waybar/config.jsonc"
if run_validate > "$TMP/bad-waybar-ref.txt" 2>&1; then bad "módulo custom ausente falha"; else ok "módulo custom ausente falha"; fi
assert_contains "erro de módulo custom" "$TMP/bad-waybar-ref.txt" "sem bloco de configuração"

# 5) Rofi .rasi inválido e tema inexistente.
make_fixture bad-rofi
printf 'configuration { sem_fechar\n' > "$FHOME/.config/rofi/config.rasi"
if run_validate > "$TMP/bad-rofi.txt" 2>&1; then bad "Rofi inválido falha"; else ok "Rofi inválido falha"; fi
assert_contains "erro de Rofi" "$TMP/bad-rofi.txt" "config do Rofi inválida"

make_fixture bad-theme
printf '@theme "~/.config/rofi/nao-existe.rasi"\nconfiguration {}\n' > "$FHOME/.config/rofi/config.rasi"
if run_validate > "$TMP/bad-theme.txt" 2>&1; then bad "tema Rofi ausente falha"; else ok "tema Rofi ausente falha"; fi
assert_contains "erro de tema Rofi" "$TMP/bad-theme.txt" "referencia tema inexistente"

# 6) greetd TOML inválido/incompleto.
make_fixture bad-greetd
printf '[default_session]\ncommand = "tuigreet"\n' > "$FETC/greetd/config.toml"
if run_validate > "$TMP/bad-greetd.txt" 2>&1; then bad "greetd incompleto falha"; else ok "greetd incompleto falha"; fi
assert_contains "erro de greetd user" "$TMP/bad-greetd.txt" "default_session.user ausente/vazio"

make_fixture bad-toml
printf '[default_session\ncommand = "tuigreet"\n' > "$FETC/greetd/config.toml"
if run_validate > "$TMP/bad-toml.txt" 2>&1; then bad "TOML inválido falha"; else ok "TOML inválido falha"; fi
assert_contains "erro de TOML" "$TMP/bad-toml.txt" "config do greetd inválida (TOML)"

# 7) Portais.
make_fixture bad-portal
printf '[outra]\nchave=valor\n' > "$FETC/xdg/xdg-desktop-portal/niri-portals.conf"
if run_validate > "$TMP/bad-portal.txt" 2>&1; then bad "portal sem preferred falha"; else ok "portal sem preferred falha"; fi
assert_contains "erro de portal" "$TMP/bad-portal.txt" "portal sem seção [preferred]"

make_fixture bad-wlr
printf '[outra]\nchooser_type=dmenu\n' > "$FHOME/.config/xdg-desktop-portal-wlr/config"
if run_validate > "$TMP/bad-wlr.txt" 2>&1; then bad "portal wlr sem screencast falha"; else ok "portal wlr sem screencast falha"; fi
assert_contains "erro de portal wlr" "$TMP/bad-wlr.txt" "portal wlr sem seção [screencast]"

# 8) Autostart sem Exec.
make_fixture bad-autostart
printf '[Desktop Entry]\nType=Application\nName=Teste\n' \
    > "$FHOME/.config/autostart/teste.desktop"
if run_validate > "$TMP/bad-autostart.txt" 2>&1; then bad "autostart sem Exec falha"; else ok "autostart sem Exec falha"; fi
assert_contains "erro de autostart" "$TMP/bad-autostart.txt" "chave Exec ausente"

# 9) Script com erro de sintaxe.
make_fixture bad-script
printf '\nif then\n' >> "$FHOME/.config/scripts/lock.sh"
if run_validate > "$TMP/bad-script.txt" 2>&1; then bad "script inválido falha"; else ok "script inválido falha"; fi
assert_contains "erro de sintaxe de script" "$TMP/bad-script.txt" "script com erro de sintaxe"

# 10) Smoke test que falha.
make_fixture bad-smoke
printf '#!/usr/bin/env bash\nexit 2\n' > "$FHOME/.config/scripts/convert.sh"
chmod +x "$FHOME/.config/scripts/convert.sh"
if run_validate > "$TMP/bad-smoke.txt" 2>&1; then bad "smoke test falho falha"; else ok "smoke test falho falha"; fi
assert_contains "erro de smoke test" "$TMP/bad-smoke.txt" "smoke test falhou"

# 11) Spawn de script ausente e sintaxe shell inválida no config.kdl.
make_fixture bad-spawn
printf '\n    Super+Shift+F12 { spawn-sh "~/.config/scripts/nao-existe.sh --flag"; }\n' \
    >> "$FHOME/.config/niri/config.kdl"
if run_validate > "$TMP/bad-spawn.txt" 2>&1; then bad "spawn ausente falha"; else ok "spawn ausente falha"; fi
assert_contains "erro de spawn ausente" "$TMP/bad-spawn.txt" "nao-existe.sh"

make_fixture bad-shell
printf '\n    Super+Shift+F11 { spawn-sh "if then"; }\n' \
    >> "$FHOME/.config/niri/config.kdl"
if run_validate > "$TMP/bad-shell.txt" 2>&1; then bad "sintaxe shell inválida falha"; else ok "sintaxe shell inválida falha"; fi
assert_contains "erro de sintaxe shell no spawn" "$TMP/bad-shell.txt" "sintaxe shell inválida"

printf '\n==> %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
