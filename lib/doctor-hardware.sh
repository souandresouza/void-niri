#!/usr/bin/env bash
# =============================================================================
# lib/doctor-hardware.sh -- camadas gráficas para doctor.sh
# =============================================================================
# Distingue cinco camadas independentes:
#   1/5 driver instalado (pacotes/firmware via XBPS)
#   2/5 módulo do kernel carregado e vinculado à GPU
#   3/5 renderizador gráfico identificado (eglinfo/glxinfo/vulkaninfo)
#   4/5 sessão Wayland funcionando (env + socket + wayland-info)
#   5/5 Niri respondendo com saídas e aceleração gráfica confirmada
#
# Requer HW_ROOT, TMP_DIR e as funções ok(), warn() e fail() de quem faz source.
# Nunca instala pacotes nem altera o sistema.
# =============================================================================

dhw_path() { printf '%s%s' "$HW_ROOT" "$1"; }

dhw_read_trim() {
    if [[ -r "$1" ]]; then
        tr -d '[:space:]' < "$1" 2> /dev/null || true
    fi
}

dhw_hex() {
    local value
    value="$(dhw_read_trim "$1")"
    value="${value,,}"
    [[ "$value" == 0x* ]] || value="0x$value"
    printf '%s' "$value"
}

dhw_module_loaded() {
    local name="${1//-/_}"
    [[ -n "$name" && -d "$(dhw_path "/sys/module/$name")" ]]
}

dhw_vendor_label() {
    case "$1" in
        0x1002) printf 'AMD' ;;
        0x8086) printf 'Intel' ;;
        0x10de) printf 'NVIDIA' ;;
        0x1af4) printf 'VirtIO' ;;
        0x15ad) printf 'VMware' ;;
        *) printf 'desconhecido (%s)' "$1" ;;
    esac
}

dhw_expected_modules() {
    case "$1" in
        0x1002) printf 'amdgpu radeon' ;;
        0x8086) printf 'i915 xe' ;;
        0x10de) printf 'nvidia_drm nvidia nouveau' ;;
        0x1af4) printf 'virtio_gpu' ;;
        0x15ad) printf 'vmwgfx' ;;
        *) printf 'amdgpu i915 xe nvidia_drm nouveau radeon virtio_gpu vmwgfx' ;;
    esac
}

dhw_cmd() {
    if command -v timeout > /dev/null 2>&1; then
        timeout 5 "$@"
    else
        "$@"
    fi
}

dhw_probe_renderer_lines() {
    # Lê a saída de um probe de renderizador e classifica em hardware/software.
    # Argumentos: arquivo com linhas candidatas e rótulo da fonte.
    local file="$1" source="$2" line lower
    while IFS= read -r line; do
        [[ -n "$line" ]] || continue
        lower="${line,,}"
        case "$lower" in
            *llvmpipe* | *softpipe* | *swrast* | *lavapipe* | *software*)
                if ! grep -qxF -- "$line" "$TMP_DIR/renderer-sw.txt" 2> /dev/null; then
                    printf '%s\n' "$line" >> "$TMP_DIR/renderer-sw.txt"
                    printf '%s\n' "$source" >> "$TMP_DIR/renderer-src.txt"
                fi
                ;;
            *)
                if ! grep -qxF -- "$line" "$TMP_DIR/renderer-hw.txt" 2> /dev/null; then
                    printf '%s\n' "$line" >> "$TMP_DIR/renderer-hw.txt"
                    printf '%s\n' "$source" >> "$TMP_DIR/renderer-src.txt"
                fi
                ;;
        esac
    done < "$file"
}

dhw_clean_line() {
    sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$1" 2> /dev/null | head -n 1 || true
}

doctor_hardware_layers() {
    printf '\nCamadas gráficas (driver -> módulo -> renderizador -> Wayland -> Niri):\n'

    local pci_root drm_root dev slot vendor device driver label
    local gpu_count=0
    local -a gpu_dirs=() gpu_slots=() gpu_vendors=() gpu_devices=() gpu_drivers=() gpu_labels=()

    pci_root="$(dhw_path /sys/bus/pci/devices)"
    if [[ -d "$pci_root" ]]; then
        local pci_class
        for dev in "$pci_root"/*; do
            [[ -e "$dev/class" ]] || continue
            pci_class="$(dhw_read_trim "$dev/class")"
            pci_class="${pci_class,,}"
            case "$pci_class" in
                0x03*) gpu_dirs+=("$dev") ;;
                *) ;;
            esac
        done
    fi
    if [[ "${#gpu_dirs[@]}" -eq 0 ]]; then
        drm_root="$(dhw_path /sys/class/drm)"
        for dev in "$drm_root"/card*/device; do
            [[ -d "$dev" && -e "$dev/vendor" ]] || continue
            gpu_dirs+=("$dev")
        done
    fi

    local real_dev
    for dev in "${gpu_dirs[@]}"; do
        real_dev="$(readlink -f "$dev" 2> /dev/null || printf '%s' "$dev")"
        slot="$(basename -- "$real_dev")"
        vendor="$(dhw_hex "$dev/vendor")"
        device="$(dhw_hex "$dev/device")"
        driver=""
        if [[ -L "$dev/driver" ]]; then
            driver="$(basename -- "$(readlink -- "$dev/driver" 2> /dev/null || true)")"
        elif [[ -r "$dev/uevent" ]]; then
            driver="$(sed -n 's/^DRIVER=//p' "$dev/uevent" 2> /dev/null | head -n 1 || true)"
        fi
        label="$(dhw_vendor_label "$vendor")"
        gpu_slots+=("$slot")
        gpu_vendors+=("$vendor")
        gpu_devices+=("$device")
        gpu_drivers+=("$driver")
        gpu_labels+=("$label")
        gpu_count=$((gpu_count + 1))
    done

    local pkgs_file="$TMP_DIR/doctor-installed-pkgs.txt"
    local have_pkgs=0
    if command -v xbps-query > /dev/null 2>&1; then
        if xbps-query -l > "$TMP_DIR/doctor-xbps-list.txt" 2> /dev/null; then
            awk '$1 == "ii" { p = $2; sub(/-[^-]+$/, "", p); print p }' \
                "$TMP_DIR/doctor-xbps-list.txt" | sort -u > "$pkgs_file"
            have_pkgs=1
        fi
    fi

    # -------------------------------------------------------------------------
    # Camada 1/5: driver instalado (pacotes/firmware).
    # -------------------------------------------------------------------------
    local layer1_ok=0
    if [[ "$gpu_count" -eq 0 ]]; then
        warn "camada 1/5 (driver instalado): não verificado — nenhuma GPU detectada em /sys"
    elif [[ "$have_pkgs" -eq 0 ]]; then
        warn "camada 1/5 (driver instalado): não verificado — xbps-query ausente ou sem resposta"
    else
        local layer1_fail=0 i
        for ((i = 0; i < gpu_count; i++)); do
            vendor="${gpu_vendors[$i]}"
            label="${gpu_labels[$i]}"
            slot="${gpu_slots[$i]}"
            local -a required=()
            local nvidia_prop=0 alt_pkg
            case "$vendor" in
                0x1002)
                    required=(mesa-dri linux-firmware-amd)
                    ;;
                0x8086)
                    required=(mesa-dri linux-firmware-intel)
                    ;;
                0x1af4 | 0x15ad)
                    required=(mesa-dri)
                    ;;
                0x10de)
                    for alt_pkg in nvidia nvidia-dkms nvidia-open nvidia-open-dkms; do
                        if grep -qxF -- "$alt_pkg" "$pkgs_file" 2> /dev/null; then
                            nvidia_prop=1
                            required=("$alt_pkg")
                            break
                        fi
                    done
                    if [[ "$nvidia_prop" -eq 0 ]]; then
                        required=(mesa-dri linux-firmware-nvidia)
                    fi
                    ;;
                *)
                    required=(mesa-dri)
                    ;;
            esac
            local missing="" pkg
            for pkg in "${required[@]}"; do
                if ! grep -qxF -- "$pkg" "$pkgs_file" 2> /dev/null; then
                    missing="$missing $pkg"
                fi
            done
            if [[ -n "$missing" ]]; then
                layer1_fail=1
                fail "camada 1/5 (driver instalado): GPU $slot ($label) — pacote(s) ausente(s):$missing"
            else
                local present_list=""
                for pkg in "${required[@]}"; do
                    present_list="$present_list $pkg"
                done
                ok "camada 1/5 (driver instalado): GPU $slot ($label) — presente(s):$present_list"
            fi
        done
        if [[ "$layer1_fail" -eq 0 ]]; then
            layer1_ok=1
        fi
    fi

    # -------------------------------------------------------------------------
    # Camada 2/5: módulo do kernel carregado e vinculado à GPU.
    # -------------------------------------------------------------------------
    local layer2_ok=1
    local layer2_checked=0
    if [[ "$gpu_count" -eq 0 ]]; then
        warn "camada 2/5 (módulo do kernel): não verificado — nenhuma GPU detectada em /sys"
        layer2_ok=0
    else
        local i
        for ((i = 0; i < gpu_count; i++)); do
            vendor="${gpu_vendors[$i]}"
            label="${gpu_labels[$i]}"
            slot="${gpu_slots[$i]}"
            driver="${gpu_drivers[$i]}"
            local bound_ok=0 loaded_candidates="" candidate
            if [[ -n "$driver" ]] && dhw_module_loaded "$driver"; then
                bound_ok=1
            fi
            for candidate in $(dhw_expected_modules "$vendor"); do
                if dhw_module_loaded "$candidate"; then
                    loaded_candidates="$loaded_candidates $candidate"
                fi
            done
            layer2_checked=1
            if [[ "$bound_ok" -eq 1 ]]; then
                ok "camada 2/5 (módulo do kernel): GPU $slot ($label) — módulo $driver carregado e vinculado"
            elif [[ -n "$loaded_candidates" ]]; then
                layer2_ok=0
                warn "camada 2/5 (módulo do kernel): GPU $slot ($label) — módulo(s) carregado(s):$loaded_candidates, mas a GPU está vinculada a '${driver:-nenhum}'"
            else
                layer2_ok=0
                fail "camada 2/5 (módulo do kernel): GPU $slot ($label) — nenhum módulo carregado (esperado: $(dhw_expected_modules "$vendor"); vinculado: ${driver:-nenhum})"
            fi
        done
        if [[ "$layer2_checked" -eq 0 ]]; then
            layer2_ok=0
        fi
    fi

    # -------------------------------------------------------------------------
    # Camada 3/5: renderizador gráfico identificado.
    # -------------------------------------------------------------------------
    : > "$TMP_DIR/renderer-hw.txt"
    : > "$TMP_DIR/renderer-sw.txt"
    : > "$TMP_DIR/renderer-src.txt"
    local probes_run=0 probe_out probe_file probe_rc
    probe_file="$TMP_DIR/doctor-renderer-probe.txt"

    if command -v eglinfo > /dev/null 2>&1; then
        probes_run=$((probes_run + 1))
        probe_out="$(dhw_cmd eglinfo 2>&1 || true)"
        printf '%s\n' "$probe_out" | grep -iE 'renderer' |
            sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' > "$probe_file" || true
        dhw_probe_renderer_lines "$probe_file" "eglinfo"
    fi
    if command -v glxinfo > /dev/null 2>&1 && [[ -n "${DISPLAY:-}" ]]; then
        probes_run=$((probes_run + 1))
        probe_out="$(dhw_cmd glxinfo -B 2>&1 || true)"
        printf '%s\n' "$probe_out" | grep -iE 'OpenGL renderer string' |
            sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' > "$probe_file" || true
        dhw_probe_renderer_lines "$probe_file" "glxinfo (XWayland)"
    fi
    if command -v vulkaninfo > /dev/null 2>&1; then
        probes_run=$((probes_run + 1))
        probe_out="$(dhw_cmd vulkaninfo --summary 2>&1 || true)"
        printf '%s\n' "$probe_out" | grep -iE 'deviceName|driverName' |
            sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' > "$probe_file" || true
        dhw_probe_renderer_lines "$probe_file" "vulkaninfo"
    fi

    local renderer_hw=0 renderer_sw=0
    local renderer_hw_line="" renderer_sw_line="" renderer_src=""
    if [[ -s "$TMP_DIR/renderer-hw.txt" ]]; then
        renderer_hw=1
        renderer_hw_line="$(dhw_clean_line "$TMP_DIR/renderer-hw.txt")"
        renderer_src="$(dhw_clean_line "$TMP_DIR/renderer-src.txt")"
        ok "camada 3/5 (renderizador gráfico): $renderer_hw_line [fonte: $renderer_src]"
    elif [[ -s "$TMP_DIR/renderer-sw.txt" ]]; then
        renderer_sw=1
        renderer_sw_line="$(dhw_clean_line "$TMP_DIR/renderer-sw.txt")"
        renderer_src="$(dhw_clean_line "$TMP_DIR/renderer-src.txt")"
        warn "camada 3/5 (renderizador gráfico): renderizador por software: $renderer_sw_line [fonte: $renderer_src] — sem aceleração por hardware"
    elif [[ "$probes_run" -eq 0 ]]; then
        warn "camada 3/5 (renderizador gráfico): não identificado — instale mesa-demos (eglinfo) ou glxinfo; aceleração não confirmada"
    else
        warn "camada 3/5 (renderizador gráfico): não identificado — probes executados ($probes_run) sem linha de renderizador; aceleração não confirmada"
    fi

    # -------------------------------------------------------------------------
    # Camada 4/5: sessão Wayland funcionando.
    # -------------------------------------------------------------------------
    local wl_ok=0 wayland_display="${WAYLAND_DISPLAY:-}"
    local session_type="${XDG_SESSION_TYPE:-}"
    local wayland_socket=""
    if [[ -z "$wayland_display" ]]; then
        fail "camada 4/5 (sessão Wayland): WAYLAND_DISPLAY vazio (execute dentro da sessão Niri/Wayland)"
    elif [[ "$wayland_display" != /* && -z "${XDG_RUNTIME_DIR:-}" ]]; then
        fail "camada 4/5 (sessão Wayland): XDG_RUNTIME_DIR vazio para WAYLAND_DISPLAY=$wayland_display"
    else
        case "$wayland_display" in
            /*) wayland_socket="$wayland_display" ;;
            *) wayland_socket="${XDG_RUNTIME_DIR}/$wayland_display" ;;
        esac
        if [[ -n "$session_type" && "$session_type" != "wayland" ]]; then
            fail "camada 4/5 (sessão Wayland): XDG_SESSION_TYPE=$session_type (esperado: wayland)"
        elif [[ ! -S "$wayland_socket" ]]; then
            fail "camada 4/5 (sessão Wayland): socket ausente: $wayland_socket"
        elif command -v wayland-info > /dev/null 2>&1; then
            probe_out="$(dhw_cmd wayland-info 2>&1)"
            probe_rc=$?
            if [[ "$probe_rc" -eq 0 ]] && grep -q "interface: 'wl_compositor'" <<< "$probe_out"; then
                wl_ok=1
                ok "camada 4/5 (sessão Wayland): funcionando — WAYLAND_DISPLAY=$wayland_display, socket ativo, wl_compositor exposto"
            else
                fail "camada 4/5 (sessão Wayland): wayland-info não conectou ao compositor (rc=$probe_rc)"
            fi
        else
            warn "camada 4/5 (sessão Wayland): socket presente ($wayland_socket), mas wayland-info ausente; conexão não testada"
        fi
    fi

    # -------------------------------------------------------------------------
    # Camada 5/5: Niri funcionando com aceleração gráfica.
    # -------------------------------------------------------------------------
    if ! command -v niri > /dev/null 2>&1; then
        fail "camada 5/5 (Niri com aceleração): niri ausente"
    else
        probe_out="$(dhw_cmd niri msg outputs 2>&1)"
        probe_rc=$?
        if [[ "$probe_rc" -ne 0 ]]; then
            local first_err
            first_err="$(printf '%s\n' "$probe_out" | head -n 1)"
            fail "camada 5/5 (Niri com aceleração): niri msg outputs falhou (rc=$probe_rc)${first_err:+: $first_err}"
        else
            local outputs_count=0
            outputs_count="$(grep -c '^Output "' <<< "$probe_out" || true)"
            if [[ "$outputs_count" -eq 0 ]]; then
                fail "camada 5/5 (Niri com aceleração): niri respondeu, mas não reportou saídas ativas"
            elif [[ "$renderer_hw" -eq 1 && "$layer1_ok" -eq 1 && "$layer2_ok" -eq 1 && "$wl_ok" -eq 1 ]]; then
                ok "camada 5/5 (Niri com aceleração): funcionando — $outputs_count saída(s); renderizador acelerado identificado ($renderer_hw_line)"
            elif [[ "$renderer_sw" -eq 1 ]]; then
                warn "camada 5/5 (Niri com aceleração): Niri respondeu ($outputs_count saída(s)), mas o renderizador é software ($renderer_sw_line); aceleração por hardware ausente"
            elif [[ "$renderer_hw" -eq 1 ]]; then
                warn "camada 5/5 (Niri com aceleração): Niri respondeu ($outputs_count saída(s)) e renderizador de hardware foi identificado, mas driver instalado, módulo ou sessão Wayland não foram validados (camadas 1/2/4 com pendência)"
            else
                warn "camada 5/5 (Niri com aceleração): Niri respondeu ($outputs_count saída(s)), mas o renderizador gráfico não foi identificado; aceleração não confirmada"
            fi
        fi
    fi
}
