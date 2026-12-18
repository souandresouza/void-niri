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
WL_RUN="$TMP/run"
mkdir -p "$WL_RUN"
python3 - "$WL_RUN/wayland-test" << 'PY' > /dev/null 2>&1 &
import socket
import sys
import time

s = socket.socket(socket.AF_UNIX)
s.bind(sys.argv[1])
s.listen(1)
time.sleep(120)
PY
WL_SOCK_PID=$!
cleanup() {
    kill "$WL_SOCK_PID" 2> /dev/null || true
    rm -rf "$TMP"
}
trap cleanup EXIT
for _ in {1..50}; do
    [[ -S "$WL_RUN/wayland-test" ]] && break
    sleep 0.05
done

STUB="$TMP/stub-bin"
mkdir -p "$STUB"
cat > "$STUB/niri" << 'EOF'
#!/bin/sh
if [ "${FAKE_NIRI_MSG_FAIL:-}" = "1" ] && [ "${1:-}" = "msg" ]; then
    printf 'erro simulado do compositor\n' >&2
    exit 1
fi
if [ "${1:-}" = "msg" ] && [ "${2:-}" = "outputs" ]; then
    if [ "${FAKE_NIRI_NO_OUTPUT:-}" != "1" ]; then
        printf 'Output "fake" (eDP-1)\n  Current mode: 1366x768 @ 60.000 Hz\n'
    fi
elif [ "${1:-}" = "msg" ] && [ "${2:-}" = "version" ]; then
    printf 'Compositor version: 26.04\n'
fi
exit 0
EOF
cat > "$STUB/waybar" << 'EOF'
#!/bin/sh
exit 0
EOF
cat > "$STUB/pactl" << 'EOF'
#!/bin/sh
exit 0
EOF
cat > "$STUB/xbps-query" << 'EOF'
#!/bin/sh
if [ "${1:-}" = "-l" ]; then
    if [ "${FAKE_XBPS_EMPTY:-}" = "1" ]; then
        exit 0
    fi
    for p in ${FAKE_XBPS_PKGS:-mesa-dri linux-firmware-amd}; do
        printf 'ii %s-1.0_1 pacote de teste\n' "$p"
    done
    exit 0
fi
exit 1
EOF
cat > "$STUB/wayland-info" << 'EOF'
#!/bin/sh
if [ "${FAKE_WAYLAND_INFO_FAIL:-}" = "1" ]; then
    exit 1
fi
printf "interface: 'wl_compositor', version: 6, name: 1\n"
printf "interface: 'wl_output', version: 4, name: 2\n"
EOF
cat > "$STUB/eglinfo" << 'EOF'
#!/bin/sh
if [ "${FAKE_RENDERER_DISABLE:-}" = "1" ]; then
    exit 1
fi
printf 'EGL platform: wayland\n'
printf 'EGL renderer: %s\n' "${FAKE_RENDERER:-AMD Radeon 610M (radeonsi, raphael_mendocino, LLVM 19)}"
EOF
cat > "$STUB/glxinfo" << 'EOF'
#!/bin/sh
if [ "${FAKE_RENDERER_DISABLE:-}" = "1" ]; then
    exit 1
fi
printf 'OpenGL renderer string: %s\n' "${FAKE_RENDERER:-AMD Radeon 610M (radeonsi, raphael_mendocino, LLVM 19)}"
EOF
cat > "$STUB/vulkaninfo" << 'EOF'
#!/bin/sh
if [ "${FAKE_RENDERER_DISABLE:-}" = "1" ]; then
    exit 1
fi
exit 0
EOF
chmod +x "$STUB/niri" "$STUB/waybar" "$STUB/pactl" "$STUB/xbps-query" \
    "$STUB/wayland-info" "$STUB/eglinfo" "$STUB/glxinfo" "$STUB/vulkaninfo"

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
    FHW="$FROOT/hw"
    mkdir -p "$FHW/sys/bus/pci/devices/0000:03:00.0" \
        "$FHW/sys/bus/pci/drivers/amdgpu" "$FHW/sys/module/amdgpu"
    printf '0x1002\n' > "$FHW/sys/bus/pci/devices/0000:03:00.0/vendor"
    printf '0x1506\n' > "$FHW/sys/bus/pci/devices/0000:03:00.0/device"
    printf '0x030000\n' > "$FHW/sys/bus/pci/devices/0000:03:00.0/class"
    ln -s "$FHW/sys/bus/pci/drivers/amdgpu" \
        "$FHW/sys/bus/pci/devices/0000:03:00.0/driver"
}

set_vendor_gpu() {
    local vendor="$1" device="$2" driver="$3"
    rm -rf "$FHW/sys/bus/pci/devices/0000:03:00.0"
    mkdir -p "$FHW/sys/bus/pci/devices/0000:03:00.0" \
        "$FHW/sys/bus/pci/drivers/$driver" "$FHW/sys/module/$driver"
    printf '%s\n' "$vendor" > "$FHW/sys/bus/pci/devices/0000:03:00.0/vendor"
    printf '%s\n' "$device" > "$FHW/sys/bus/pci/devices/0000:03:00.0/device"
    printf '0x030000\n' > "$FHW/sys/bus/pci/devices/0000:03:00.0/class"
    ln -s "$FHW/sys/bus/pci/drivers/$driver" \
        "$FHW/sys/bus/pci/devices/0000:03:00.0/driver"
}

run_doctor() {
    local wl_display="${TEST_WAYLAND_DISPLAY-wayland-test}"
    local xdg_type="${TEST_XDG_SESSION_TYPE-wayland}"
    HOME="$FHOME" XDG_CONFIG_HOME="$FHOME/.config" \
        XDG_RUNTIME_DIR="$WL_RUN" WAYLAND_DISPLAY="$wl_display" \
        XDG_SESSION_TYPE="$xdg_type" \
        VOID_NIRI_ROOT="$FROOT" VOID_NIRI_HW_ROOT="$FROOT/hw" \
        VOID_NIRI_DEPS_MANIFEST="$MANIFEST" \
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
assert_contains "camada 1 driver instalado OK" "$TMP/ok.txt" "[OK] camada 1/5 (driver instalado): GPU 0000:03:00.0 (AMD) — presente(s): mesa-dri linux-firmware-amd"
assert_contains "camada 2 módulo carregado OK" "$TMP/ok.txt" "[OK] camada 2/5 (módulo do kernel): GPU 0000:03:00.0 (AMD) — módulo amdgpu carregado e vinculado"
assert_contains "camada 3 renderizador identificado OK" "$TMP/ok.txt" "[OK] camada 3/5 (renderizador gráfico): EGL renderer: AMD Radeon 610M"
assert_contains "camada 4 Wayland funcionando OK" "$TMP/ok.txt" "[OK] camada 4/5 (sessão Wayland): funcionando"
assert_contains "camada 5 Niri acelerado OK" "$TMP/ok.txt" "[OK] camada 5/5 (Niri com aceleração): funcionando — 1 saída(s); renderizador acelerado identificado"
assert_contains "serviço dbus habilitado" "$TMP/ok.txt" "serviço dbus: habilitado"
assert_contains "PipeWire responde" "$TMP/ok.txt" "PipeWire/PulseAudio respondendo"
assert_contains "portal configurado" "$TMP/ok.txt" "portal configurado"
assert_contains "configs sincronizadas" "$TMP/ok.txt" "arquivos principais sincronizados"
assert_contains "resumo sem erros" "$TMP/ok.txt" "Resumo: 0 erro(s)"

# 3) Comando obrigatório ausente -> erro e exit != 0.
make_fixture missing-cmd
cp "$MANIFEST" "$TMP/deps-bad.tsv"
printf 'comando-inexistente\tpacote-x\t1\n' >> "$TMP/deps-bad.tsv"
if HOME="$FHOME" XDG_CONFIG_HOME="$FHOME/.config" \
    XDG_RUNTIME_DIR="$WL_RUN" WAYLAND_DISPLAY="wayland-test" XDG_SESSION_TYPE="wayland" \
    VOID_NIRI_ROOT="$FROOT" VOID_NIRI_HW_ROOT="$FROOT/hw" \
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

# 14) Driver instalado, mas módulo do kernel ausente -> camada 1 OK, camada 2 ERRO.
make_fixture no-module
rm -rf "$FROOT/hw/sys/module/amdgpu"
if run_doctor > "$TMP/no-module.txt" 2>&1; then bad "módulo ausente gera exit != 0"; else ok "módulo ausente gera exit != 0"; fi
assert_contains "camada 1 continua OK sem módulo" "$TMP/no-module.txt" \
    "[OK] camada 1/5 (driver instalado): GPU 0000:03:00.0 (AMD) — presente(s): mesa-dri linux-firmware-amd"
assert_contains "camada 2 acusa módulo ausente" "$TMP/no-module.txt" \
    "[ERRO] camada 2/5 (módulo do kernel): GPU 0000:03:00.0 (AMD) — nenhum módulo carregado"
assert_contains "camada 5 não declara aceleração sem módulo" "$TMP/no-module.txt" \
    "[AVISO] camada 5/5 (Niri com aceleração): Niri respondeu"
assert_not_contains "camada 5 não fica OK sem módulo" "$TMP/no-module.txt" \
    "[OK] camada 5/5 (Niri com aceleração)"

# 15) Módulo carregado, mas pacote de driver ausente -> camada 1 ERRO, camada 2 OK.
make_fixture no-driver
if FAKE_XBPS_EMPTY=1 run_doctor > "$TMP/no-driver.txt" 2>&1; then bad "driver ausente gera exit != 0"; else ok "driver ausente gera exit != 0"; fi
assert_contains "camada 1 acusa pacote ausente" "$TMP/no-driver.txt" \
    "[ERRO] camada 1/5 (driver instalado): GPU 0000:03:00.0 (AMD) — pacote(s) ausente(s): mesa-dri linux-firmware-amd"
assert_contains "camada 2 permanece OK sem pacote" "$TMP/no-driver.txt" \
    "[OK] camada 2/5 (módulo do kernel): GPU 0000:03:00.0 (AMD) — módulo amdgpu carregado e vinculado"
assert_contains "camada 5 não declara aceleração sem driver" "$TMP/no-driver.txt" \
    "[AVISO] camada 5/5 (Niri com aceleração)"

# 16) Renderizador por software -> camadas 3 e 5 em AVISO, nunca OK.
make_fixture sw-renderer
if FAKE_RENDERER="llvmpipe (LLVM 19, 256 bits)" run_doctor > "$TMP/sw-renderer.txt" 2>&1; then
    ok "renderizador software não quebra exit (aviso)"
else
    bad "renderizador software não quebra exit (aviso)"
fi
assert_contains "camada 3 detecta software" "$TMP/sw-renderer.txt" \
    "[AVISO] camada 3/5 (renderizador gráfico): renderizador por software: EGL renderer: llvmpipe"
assert_contains "camada 5 recusa aceleração com software" "$TMP/sw-renderer.txt" \
    "[AVISO] camada 5/5 (Niri com aceleração): Niri respondeu (1 saída(s)), mas o renderizador é software"
assert_not_contains "camada 5 não fica OK com software" "$TMP/sw-renderer.txt" \
    "[OK] camada 5/5 (Niri com aceleração)"

# 17) Renderizador não identificado (sem saída útil dos probes) -> AVISO, não OK.
make_fixture no-renderer
if FAKE_RENDERER_DISABLE=1 run_doctor > "$TMP/no-renderer.txt" 2>&1; then
    ok "renderizador não identificado não quebra exit (aviso)"
else
    bad "renderizador não identificado não quebra exit (aviso)"
fi
assert_contains "camada 3 não identificado" "$TMP/no-renderer.txt" \
    "[AVISO] camada 3/5 (renderizador gráfico): não identificado"
assert_contains "camada 5 não confirma aceleração" "$TMP/no-renderer.txt" \
    "[AVISO] camada 5/5 (Niri com aceleração): Niri respondeu (1 saída(s)), mas o renderizador gráfico não foi identificado"
assert_not_contains "camada 5 não fica OK sem renderizador" "$TMP/no-renderer.txt" \
    "[OK] camada 5/5 (Niri com aceleração)"

# 18) Sessão Wayland ausente -> camada 4 ERRO, camada 5 não OK.
make_fixture no-wayland
if TEST_WAYLAND_DISPLAY="" run_doctor > "$TMP/no-wayland.txt" 2>&1; then
    bad "Wayland ausente gera exit != 0"
else
    ok "Wayland ausente gera exit != 0"
fi
assert_contains "camada 4 acusa WAYLAND_DISPLAY vazio" "$TMP/no-wayland.txt" \
    "[ERRO] camada 4/5 (sessão Wayland): WAYLAND_DISPLAY vazio"
assert_contains "camada 5 fica em aviso sem Wayland" "$TMP/no-wayland.txt" \
    "[AVISO] camada 5/5 (Niri com aceleração)"
assert_not_contains "camada 5 não fica OK sem Wayland" "$TMP/no-wayland.txt" \
    "[OK] camada 5/5 (Niri com aceleração)"

# 19) wayland-info falhando -> camada 4 ERRO de conexão.
make_fixture wayland-fail
if FAKE_WAYLAND_INFO_FAIL=1 run_doctor > "$TMP/wayland-fail.txt" 2>&1; then
    bad "wayland-info falho gera exit != 0"
else
    ok "wayland-info falho gera exit != 0"
fi
assert_contains "camada 4 cita falha de conexão" "$TMP/wayland-fail.txt" \
    "[ERRO] camada 4/5 (sessão Wayland): wayland-info não conectou ao compositor"

# 20) Niri não responde -> camada 5 ERRO (mesmo com driver/módulo/renderizador OK).
make_fixture niri-fail
if FAKE_NIRI_MSG_FAIL=1 run_doctor > "$TMP/niri-fail.txt" 2>&1; then
    bad "Niri não respondendo gera exit != 0"
else
    ok "Niri não respondendo gera exit != 0"
fi
assert_contains "camadas 1-4 seguem OK" "$TMP/niri-fail.txt" \
    "[OK] camada 4/5 (sessão Wayland): funcionando"
assert_contains "camada 5 acusa IPC do Niri" "$TMP/niri-fail.txt" \
    "[ERRO] camada 5/5 (Niri com aceleração): niri msg outputs falhou"

# 21) Niri responde sem saídas -> camada 5 ERRO.
make_fixture niri-no-output
if FAKE_NIRI_NO_OUTPUT=1 run_doctor > "$TMP/niri-no-output.txt" 2>&1; then
    bad "Niri sem saídas gera exit != 0"
else
    ok "Niri sem saídas gera exit != 0"
fi
assert_contains "camada 5 acusa ausência de saídas" "$TMP/niri-no-output.txt" \
    "[ERRO] camada 5/5 (Niri com aceleração): niri respondeu, mas não reportou saídas ativas"

# 22) Sem GPU detectada -> camadas 1/2/5 em AVISO, nunca OK.
make_fixture no-gpu
rm -rf "$FROOT/hw"
if run_doctor > "$TMP/no-gpu.txt" 2>&1; then
    ok "sem GPU não quebra exit (avisos)"
else
    bad "sem GPU não quebra exit (avisos)"
fi
assert_contains "camada 1 não verifica sem GPU" "$TMP/no-gpu.txt" \
    "[AVISO] camada 1/5 (driver instalado): não verificado — nenhuma GPU detectada"
assert_contains "camada 2 não verifica sem GPU" "$TMP/no-gpu.txt" \
    "[AVISO] camada 2/5 (módulo do kernel): não verificado — nenhuma GPU detectada"
assert_not_contains "camada 1 não fica OK sem GPU" "$TMP/no-gpu.txt" \
    "[OK] camada 1/5 (driver instalado)"
assert_not_contains "camada 5 não fica OK sem GPU" "$TMP/no-gpu.txt" \
    "[OK] camada 5/5 (Niri com aceleração)"

# 23) Intel sintética: fixtures das camadas 1 e 2 (não é validação em hardware).
make_fixture intel
set_vendor_gpu "0x8086" "0x9a49" "i915"
if FAKE_XBPS_PKGS="mesa-dri linux-firmware-intel" run_doctor > "$TMP/intel.txt" 2>&1; then
    ok "fixture Intel: camadas gráficas OK"
else
    bad "fixture Intel: camadas gráficas OK"
fi
assert_contains "Intel camada 1 usa firmware Intel" "$TMP/intel.txt" \
    "[OK] camada 1/5 (driver instalado): GPU 0000:03:00.0 (Intel) — presente(s): mesa-dri linux-firmware-intel"
assert_contains "Intel camada 2 aceita i915" "$TMP/intel.txt" \
    "[OK] camada 2/5 (módulo do kernel): GPU 0000:03:00.0 (Intel) — módulo i915 carregado e vinculado"

# 24) NVIDIA sintética (nouveau/Mesa): camadas 1 e 2 (sem validar hardware).
make_fixture nvidia-nouveau
set_vendor_gpu "0x10de" "0x2204" "nouveau"
if FAKE_XBPS_PKGS="mesa-dri linux-firmware-nvidia" run_doctor > "$TMP/nvidia-nouveau.txt" 2>&1; then
    ok "fixture NVIDIA nouveau: camadas gráficas OK"
else
    bad "fixture NVIDIA nouveau: camadas gráficas OK"
fi
assert_contains "NVIDIA sem proprietário usa mesa/firmware" "$TMP/nvidia-nouveau.txt" \
    "[OK] camada 1/5 (driver instalado): GPU 0000:03:00.0 (NVIDIA) — presente(s): mesa-dri linux-firmware-nvidia"
assert_contains "NVIDIA camada 2 aceita nouveau" "$TMP/nvidia-nouveau.txt" \
    "[OK] camada 2/5 (módulo do kernel): GPU 0000:03:00.0 (NVIDIA) — módulo nouveau carregado e vinculado"

# 25) NVIDIA proprietária sintética: reconhece pacote nvidia e módulo nvidia.
make_fixture nvidia-prop
set_vendor_gpu "0x10de" "0x2204" "nvidia"
if FAKE_XBPS_PKGS="nvidia" run_doctor > "$TMP/nvidia-prop.txt" 2>&1; then
    ok "fixture NVIDIA proprietária: camadas gráficas OK"
else
    bad "fixture NVIDIA proprietária: camadas gráficas OK"
fi
assert_contains "NVIDIA proprietária detecta pacote nvidia" "$TMP/nvidia-prop.txt" \
    "[OK] camada 1/5 (driver instalado): GPU 0000:03:00.0 (NVIDIA) — presente(s): nvidia"
assert_contains "NVIDIA proprietária aceita módulo nvidia" "$TMP/nvidia-prop.txt" \
    "[OK] camada 2/5 (módulo do kernel): GPU 0000:03:00.0 (NVIDIA) — módulo nvidia carregado e vinculado"

printf '\n==> %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
