#!/bin/sh
# =============================================================================
# detect-hardware.sh -- pré-voo de hardware do void-niri (somente leitura)
# =============================================================================
#
# Uso:
#   ./detect-hardware.sh                 Detecta GPU, notebook e saídas
#   ./detect-hardware.sh --manifest FILE Marca pacotes já presentes no manifesto
#   ./detect-hardware.sh --manifest A --manifest B
#   ./detect-hardware.sh --help
#
# Lê /sys, /proc e manifestos XBPS; nunca instala nem altera nada.
# Sugere pacotes de driver/firmware e avisos (ex.: NVIDIA nonfree, HiDPI,
# múltiplas saídas). Detalhes em docs/hardware.md.
#
# Variáveis (testes):
#   VOID_NIRI_HW_ROOT=<dir>  prefixo alternativo para /sys e /proc
# =============================================================================

set -eu

HW_ROOT="${VOID_NIRI_HW_ROOT:-}"
HW_ROOT="${HW_ROOT%/}"
TMP_DIR=""
HAS_MANIFEST=0

cleanup() {
    if [ -n "$TMP_DIR" ]; then
        rm -rf -- "$TMP_DIR"
    fi
}
trap cleanup EXIT HUP INT TERM

usage() {
    sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
}

die() {
    printf '[detect-hardware] ERRO: %s\n' "$*" >&2
    exit 1
}

info() { printf '[INFO] %s\n' "$*"; }
warn() { printf '[AVISO] %s\n' "$*"; }

while [ $# -gt 0 ]; do
    case "$1" in
        --manifest)
            [ $# -ge 2 ] || die "--manifest requer um arquivo"
            [ -f "$2" ] || die "manifesto não encontrado: $2"
            if [ -z "$TMP_DIR" ]; then
                TMP_DIR=$(mktemp -d) || die "não foi possível criar diretório temporário"
                : > "$TMP_DIR/manifest.txt"
            fi
            cat -- "$2" >> "$TMP_DIR/manifest.txt"
            HAS_MANIFEST=1
            shift
            ;;
        --help | -h) usage ;;
        *) die "opção desconhecida: $1 (use --help)" ;;
    esac
    shift
done

read_trim() {
    if [ -r "$1" ]; then
        tr -d '[:space:]' < "$1" 2> /dev/null || true
    fi
}

manifest_has() {
    [ "$HAS_MANIFEST" -eq 1 ] || return 1
    grep -qxF -- "$1" "$TMP_DIR/manifest.txt" 2> /dev/null
}

normalize_hex() {
    value=$(printf '%s' "$1" | tr 'A-F' 'a-f')
    case "$value" in
        0x*) printf '%s' "$value" ;;
        *) printf '0x%s' "$value" ;;
    esac
}

print_pkg_groups() {
    all=""
    missing=""
    present=""
    for pkg in "$@"; do
        case " $all " in
            *" $pkg "*) continue ;;
        esac
        all="$all $pkg"
        if manifest_has "$pkg"; then
            present="$present $pkg"
        else
            missing="$missing $pkg"
        fi
    done
    if [ "$HAS_MANIFEST" -eq 1 ]; then
        if [ -n "$missing" ]; then
            printf '  pacotes sugeridos (ausentes do manifesto):%s\n' "$missing"
        fi
        if [ -n "$present" ]; then
            printf '  pacotes sugeridos (já no manifesto):%s\n' "$present"
        fi
    elif [ -n "$all" ]; then
        printf '  pacotes sugeridos:%s\n' "$all"
    fi
}

GPU_COUNT=0
SEEN_DEVICES=""
ACTIVE_GPUS=""

report_gpu() {
    slot="$1"
    vendor="$2"
    device="$3"
    driver="$4"
    driver_txt=""
    if [ -n "$driver" ]; then
        driver_txt=", driver $driver"
    fi
    GPU_COUNT=$((GPU_COUNT + 1))
    case "$vendor" in
        0x1002)
            ACTIVE_GPUS="${ACTIVE_GPUS} amd"
            printf 'GPU %d: AMD [%s, %s:%s%s]\n' "$GPU_COUNT" "$slot" "$vendor" "$device" "$driver_txt"
            print_pkg_groups mesa-vulkan-radeon mesa-vaapi vulkan-loader linux-firmware-amd
            ;;
        0x8086)
            ACTIVE_GPUS="${ACTIVE_GPUS} intel"
            printf 'GPU %d: Intel [%s, %s:%s%s]\n' "$GPU_COUNT" "$slot" "$vendor" "$device" "$driver_txt"
            print_pkg_groups mesa-vulkan-intel intel-media-driver vulkan-loader linux-firmware-intel
            printf '  nota: GPUs Intel antigas podem usar libva-intel-driver no lugar de intel-media-driver\n'
            ;;
        0x10de)
            ACTIVE_GPUS="${ACTIVE_GPUS} nvidia"
            printf 'GPU %d: NVIDIA [%s, %s:%s%s]\n' "$GPU_COUNT" "$slot" "$vendor" "$device" "$driver_txt"
            warn "GPU NVIDIA detectada: o driver proprietário (nonfree) não está no manifesto base"
            printf '  instale manualmente após habilitar void-repo-nonfree: nvidia ou nvidia-dkms\n'
            printf '  ative o KMS no boot (nvidia_drm.modeset=1); veja docs/hardware.md\n'
            print_pkg_groups nvidia-vaapi-driver linux-firmware-nvidia
            ;;
        0x1af4)
            printf 'GPU %d: VirtIO [%s, %s:%s%s]\n' "$GPU_COUNT" "$slot" "$vendor" "$device" "$driver_txt"
            print_pkg_groups mesa-dri mesa-vulkan-lavapipe vulkan-loader
            ;;
        0x15ad)
            printf 'GPU %d: VMware [%s, %s:%s%s]\n' "$GPU_COUNT" "$slot" "$vendor" "$device" "$driver_txt"
            print_pkg_groups mesa-dri mesa-vulkan-lavapipe vulkan-loader
            ;;
        *)
            printf 'GPU %d: fabricante desconhecido [%s, %s:%s%s]\n' "$GPU_COUNT" "$slot" "$vendor" "$device" "$driver_txt"
            warn "GPU com vendor $vendor não reconhecido; verifique driver/firmware no Void"
            ;;
    esac
}

scan_gpu_device() {
    dev="$1"
    [ -e "$dev/vendor" ] || return 0
    slot=$(basename -- "$dev")
    if [ -L "$dev" ]; then
        target=$(readlink -- "$dev" 2> /dev/null || true)
        if [ -n "$target" ]; then
            slot=$(basename -- "${target%/}")
        fi
    fi
    case " $SEEN_DEVICES " in
        *" $slot "*) return 0 ;;
    esac
    SEEN_DEVICES="$SEEN_DEVICES $slot"
    vendor=$(normalize_hex "$(read_trim "$dev/vendor")")
    device=$(normalize_hex "$(read_trim "$dev/device")")
    driver=""
    if [ -L "$dev/driver" ]; then
        driver=$(basename -- "$(readlink -- "$dev/driver" 2> /dev/null || true)")
    elif [ -r "$dev/uevent" ]; then
        driver=$(sed -n 's/^DRIVER=//p' "$dev/uevent" 2> /dev/null | head -n 1 || true)
    fi
    report_gpu "$slot" "$vendor" "$device" "$driver"
}

# 1) GPUs PCI (caminho normal em desktops/notebooks x86_64).
for dev in "$HW_ROOT"/sys/bus/pci/devices/*; do
    [ -e "$dev/class" ] || continue
    class=$(read_trim "$dev/class")
    case "$class" in
        0x03*) scan_gpu_device "$dev" ;;
        *) ;;
    esac
done

# 2) Fallback para DRM (SoCs/ARM sem barramento PCI exposto).
if [ "$GPU_COUNT" -eq 0 ]; then
    for dev in "$HW_ROOT"/sys/class/drm/card*/device; do
        [ -d "$dev" ] || continue
        scan_gpu_device "$dev"
    done
fi

if [ "$GPU_COUNT" -eq 0 ]; then
    info "nenhuma GPU detectada em /sys/bus/pci/devices ou /sys/class/drm (VM/container?)"
else
    case "$GPU_COUNT" in
        1) info "1 GPU detectada" ;;
        *) info "$GPU_COUNT GPUs detectadas; em notebook híbrido (Optimus) veja docs/hardware.md" ;;
    esac
fi

# 3) CPU (firmware/microcódigo).
CPU_VENDOR=""
if [ -r "$HW_ROOT/proc/cpuinfo" ]; then
    CPU_VENDOR=$(sed -n 's/^vendor_id[[:space:]]*:[[:space:]]*//p' "$HW_ROOT/proc/cpuinfo" 2> /dev/null |
        head -n 1 | tr -d '\r')
fi
case "$CPU_VENDOR" in
    AuthenticAMD)
        printf 'CPU: AMD\n'
        if [ "$HAS_MANIFEST" -eq 1 ] && manifest_has linux-firmware-amd; then
            printf '  firmware já no manifesto: linux-firmware-amd\n'
        else
            printf '  pacotes sugeridos: linux-firmware-amd\n'
        fi
        ;;
    GenuineIntel)
        printf 'CPU: Intel\n'
        if [ "$HAS_MANIFEST" -eq 1 ] && manifest_has linux-firmware-intel; then
            printf '  firmware já no manifesto: linux-firmware-intel\n'
        else
            printf '  pacotes sugeridos: linux-firmware-intel\n'
        fi
        ;;
    *) ;;
esac

# 4) Notebook / portátil.
IS_LAPTOP=0
for bat in "$HW_ROOT"/sys/class/power_supply/BAT*; do
    if [ -d "$bat" ]; then
        IS_LAPTOP=1
    fi
done
CHASSIS=$(read_trim "$HW_ROOT/sys/class/dmi/id/chassis_type")
case "$CHASSIS" in
    8 | 9 | 10 | 11 | 14) IS_LAPTOP=1 ;;
    *) ;;
esac
if [ "$IS_LAPTOP" -eq 1 ]; then
    printf 'Formato: notebook/portátil detectado\n'
    print_pkg_groups light brightnessctl acpi sof-firmware upower power-profiles-daemon
    printf '  dicas: brilho/suspensão em docs/hardware.md; HiDPI em output "<saída>" { scale ... }\n'
else
    printf 'Formato: desktop/estação fixa (ou sem bateria detectada)\n'
fi

# 5) Saídas conectadas e HiDPI/múltiplos monitores.
CONNECTED=0
for status_file in "$HW_ROOT"/sys/class/drm/card*-*/status; do
    [ -f "$status_file" ] || continue
    status=$(read_trim "$status_file")
    if [ "$status" = "connected" ]; then
        CONNECTED=$((CONNECTED + 1))
    fi
done
if [ "$CONNECTED" -ge 2 ]; then
    info "múltiplas saídas conectadas: $CONNECTED (configure blocos output/scale em ~/.config/niri/config.kdl; veja docs/hardware.md)"
elif [ "$CONNECTED" -eq 1 ]; then
    info "saída conectada detectada: 1"
else
    info "nenhuma saída com status connected em /sys/class/drm (VM/headless?)"
fi

# 6) Resumo final.
SUMMARY="pré-voo concluído (somente leitura)"
if [ "$HAS_MANIFEST" -eq 1 ]; then
    SUMMARY="$SUMMARY; sugestões foram comparadas com o manifesto informado"
fi
printf '%s\n' "$SUMMARY"
