#!/usr/bin/env bash
# Testes de detect-hardware.sh com /sys e /proc sintéticos.
# Uso: bash tests/test_detect_hardware.sh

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

assert_contains() {
    local name="$1" file="$2" want="$3"
    if grep -qF -- "$want" "$file"; then ok "$name"; else bad "$name (missing: $want)"; fi
}

assert_not_contains() {
    local name="$1" file="$2" unwanted="$3"
    if grep -qF -- "$unwanted" "$file"; then bad "$name (found: $unwanted)"; else ok "$name"; fi
}

TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

HW="$TMP/hw"
mkdir -p "$HW/sys/bus/pci/devices" "$HW/sys/class/drm" "$HW/sys/class/power_supply" \
    "$HW/sys/class/dmi/id" "$HW/proc"

add_pci_gpu() {
    local slot="$1" vendor="$2" device="$3" driver="$4"
    local dev="$HW/sys/bus/pci/devices/$slot"
    mkdir -p "$dev"
    printf '%s\n' "$vendor" > "$dev/vendor"
    printf '%s\n' "$device" > "$dev/device"
    printf '0x030000\n' > "$dev/class"
    if [[ -n "$driver" ]]; then
        mkdir -p "$HW/sys/bus/pci/drivers/$driver"
        ln -s "../../drivers/$driver" "$dev/driver"
    fi
}

# 1) AMD + NVIDIA, CPU Intel, notebook, duas saídas e manifesto parcial.
add_pci_gpu "0000:01:00.0" "0x1002" "0x73bf" "amdgpu"
add_pci_gpu "0000:02:00.0" "0x10de" "0x2204" ""
printf 'DRIVER=nvidia\n' > "$HW/sys/bus/pci/devices/0000:02:00.0/uevent"
printf 'vendor_id\t: GenuineIntel\nmodel name\t: teste\n' > "$HW/proc/cpuinfo"
printf '10\n' > "$HW/sys/class/dmi/id/chassis_type"
mkdir -p "$HW/sys/class/power_supply/BAT0"
mkdir -p "$HW/sys/class/drm/card0-eDP-1" "$HW/sys/class/drm/card0-HDMI-A-1"
printf 'connected\n' > "$HW/sys/class/drm/card0-eDP-1/status"
printf 'connected\n' > "$HW/sys/class/drm/card0-HDMI-A-1/status"
MANIFEST="$TMP/manifest.txt"
printf 'linux-firmware-amd\nlinux-firmware-intel\nmesa-vulkan-radeon\nlight\n' > "$MANIFEST"

if VOID_NIRI_HW_ROOT="$HW" sh "$ROOT/detect-hardware.sh" --manifest "$MANIFEST" > "$TMP/rich.txt" 2>&1; then
    ok "detecção com hardware rico"
else
    bad "detecção com hardware rico"
fi
assert_contains "GPU AMD detectada" "$TMP/rich.txt" "GPU 1: AMD"
assert_contains "driver amdgpu" "$TMP/rich.txt" "driver amdgpu"
assert_contains "GPU NVIDIA detectada" "$TMP/rich.txt" "GPU 2: NVIDIA"
assert_contains "driver nvidia via uevent" "$TMP/rich.txt" "driver nvidia"
assert_contains "conta duas GPUs" "$TMP/rich.txt" "2 GPUs detectadas"
assert_contains "aviso NVIDIA nonfree" "$TMP/rich.txt" "void-repo-nonfree"
assert_contains "CPU Intel" "$TMP/rich.txt" "CPU: Intel"
assert_contains "firmware Intel já no manifesto" "$TMP/rich.txt" "firmware já no manifesto: linux-firmware-intel"
assert_contains "notebook detectado" "$TMP/rich.txt" "notebook/portátil detectado"
assert_contains "pacote de notebook no manifesto" "$TMP/rich.txt" "pacotes sugeridos (já no manifesto): light"
assert_contains "pacotes de notebook ausentes" "$TMP/rich.txt" "brightnessctl acpi sof-firmware upower power-profiles-daemon"
assert_contains "múltiplas saídas" "$TMP/rich.txt" "múltiplas saídas conectadas: 2"
assert_contains "Vulkan AMD já no manifesto" "$TMP/rich.txt" "pacotes sugeridos (já no manifesto): mesa-vulkan-radeon"
assert_contains "VA-API AMD ausente" "$TMP/rich.txt" "pacotes sugeridos (ausentes do manifesto): mesa-vaapi vulkan-loader"
assert_contains "resumo compara manifesto" "$TMP/rich.txt" "sugestões foram comparadas com o manifesto informado"

# 2) AMD sem manifesto: tudo aparece como sugestão e desktop sem bateria.
HW2="$TMP/hw2"
mkdir -p "$HW2/sys/bus/pci/devices" "$HW2/sys/class/drm" "$HW2/sys/class/power_supply" \
    "$HW2/sys/class/dmi/id" "$HW2/proc"
add_pci_gpu() {
    local slot="$1" vendor="$2" device="$3" driver="$4"
    local dev="$HW2/sys/bus/pci/devices/$slot"
    mkdir -p "$dev"
    printf '%s\n' "$vendor" > "$dev/vendor"
    printf '%s\n' "$device" > "$dev/device"
    printf '0x030000\n' > "$dev/class"
    if [[ -n "$driver" ]]; then
        mkdir -p "$HW2/sys/bus/pci/drivers/$driver"
        ln -s "../../drivers/$driver" "$dev/driver"
    fi
}
add_pci_gpu "0000:03:00.0" "0x1002" "0x164c" "amdgpu"
printf 'vendor_id\t: AuthenticAMD\n' > "$HW2/proc/cpuinfo"
printf '3\n' > "$HW2/sys/class/dmi/id/chassis_type"

if VOID_NIRI_HW_ROOT="$HW2" sh "$ROOT/detect-hardware.sh" > "$TMP/minimal.txt" 2>&1; then
    ok "detecção sem manifesto"
else
    bad "detecção sem manifesto"
fi
assert_contains "uma GPU" "$TMP/minimal.txt" "1 GPU detectada"
assert_contains "sugestões AMD" "$TMP/minimal.txt" "pacotes sugeridos: mesa-vulkan-radeon mesa-vaapi vulkan-loader linux-firmware-amd"
assert_contains "CPU AMD" "$TMP/minimal.txt" "CPU: AMD"
assert_contains "desktop sem bateria" "$TMP/minimal.txt" "desktop/estação fixa"
assert_contains "nenhuma saída DRM" "$TMP/minimal.txt" "nenhuma saída com status connected"
assert_not_contains "não avisa NVIDIA" "$TMP/minimal.txt" "GPU NVIDIA detectada"

# 3) Fallback DRM sem barramento PCI (VirtIO) e uma saída conectada.
HW3="$TMP/hw3"
mkdir -p "$HW3/sys/bus/pci/devices" "$HW3/sys/class/drm/card0/device" \
    "$HW3/sys/class/drm/card0-DP-1" "$HW3/sys/class/power_supply" "$HW3/sys/class/dmi/id" "$HW3/proc"
printf '0x1af4\n' > "$HW3/sys/class/drm/card0/device/vendor"
printf '0x1050\n' > "$HW3/sys/class/drm/card0/device/device"
printf 'DRIVER=virtio_gpu\n' > "$HW3/sys/class/drm/card0/device/uevent"
printf 'connected\n' > "$HW3/sys/class/drm/card0-DP-1/status"

if VOID_NIRI_HW_ROOT="$HW3" sh "$ROOT/detect-hardware.sh" > "$TMP/virtio.txt" 2>&1; then
    ok "fallback DRM VirtIO"
else
    bad "fallback DRM VirtIO"
fi
assert_contains "GPU VirtIO" "$TMP/virtio.txt" "GPU 1: VirtIO"
assert_contains "driver virtio_gpu" "$TMP/virtio.txt" "driver virtio_gpu"
assert_contains "Vulkan software" "$TMP/virtio.txt" "mesa-vulkan-lavapipe"
assert_contains "uma saída conectada" "$TMP/virtio.txt" "saída conectada detectada: 1"

# 4) Ambiente sem GPU/saída (container/headless) não falha.
HW4="$TMP/hw4"
mkdir -p "$HW4/sys/bus/pci/devices" "$HW4/sys/class/drm" "$HW4/sys/class/power_supply" "$HW4/proc"
if VOID_NIRI_HW_ROOT="$HW4" sh "$ROOT/detect-hardware.sh" > "$TMP/empty.txt" 2>&1; then
    ok "ambiente sem GPU"
else
    bad "ambiente sem GPU"
fi
assert_contains "aviso sem GPU" "$TMP/empty.txt" "nenhuma GPU detectada"
assert_contains "aviso sem saída" "$TMP/empty.txt" "nenhuma saída com status connected"
assert_contains "formato desktop" "$TMP/empty.txt" "desktop/estação fixa"

# 5) --help e opções inválidas.
if sh "$ROOT/detect-hardware.sh" --help > "$TMP/help.txt" 2>&1; then
    ok "--help"
else
    bad "--help"
fi
assert_contains "help descreve uso" "$TMP/help.txt" "./detect-hardware.sh --manifest FILE"
assert_contains "help descreve variável de teste" "$TMP/help.txt" "VOID_NIRI_HW_ROOT"

if sh "$ROOT/detect-hardware.sh" --manifest "$TMP/nao-existe.txt" > "$TMP/bad-manifest.txt" 2>&1; then
    bad "manifesto inexistente rejeitado"
else
    ok "manifesto inexistente rejeitado"
fi
assert_contains "erro cita manifesto" "$TMP/bad-manifest.txt" "manifesto não encontrado"

if sh "$ROOT/detect-hardware.sh" --opcao-invalida > "$TMP/bad-opt.txt" 2>&1; then
    bad "opção inválida rejeitada"
else
    ok "opção inválida rejeitada"
fi
assert_contains "erro cita opção" "$TMP/bad-opt.txt" "opção desconhecida"

printf '\n==> %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
