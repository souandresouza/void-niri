#!/usr/bin/env bash

# Grava a tela (e opcionalmente áudio) e gerencia o ciclo (start/stop/arquivo).
#
# Two engines are available:
#   gpu-screen-recorder (default) - hardware encoder; áudio via GPU_OPTS (-a ...)
#   wl-screenrec (--wl-screenrec) - 3 audio modes: Only Sound, Micro and Sound, No Sound
#
# Without arguments it toggles: starts recording (gpu-screen-recorder), or stops
# the active one.
# Options:
#   --gpu            Start with gpu-screen-recorder (padrão, mantido por compatibilidade)
#   --wl-screenrec   Use wl-screenrec instead (3 modos de áudio)
#   -h, --help       Show this help message

# Load configurations
# shellcheck source=/dev/null
[ -f "$HOME/cadroccfg/setting.sh" ] && source "$HOME/cadroccfg/setting.sh"

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    cat << 'EOF'
Usage: record.sh [--gpu|--wl-screenrec]
Record the screen with audio, or stop the recording that is running.

Options:
    --gpu            Use gpu-screen-recorder (hardware encoder, default)
    --wl-screenrec   Use wl-screenrec instead (3 audio modes)
    -h, --help       Show this help message
EOF
    exit 0
fi

# Defaults
SCREENREC_SAVE_DIR=${SCREENREC_SAVE_DIR:-"$(xdg-user-dir VIDEOS)"}
REC_COMMAND=${REC_COMMAND:-"wl-screenrec"}
REC_OPTS=${REC_OPTS:-"--max-fps 60"}

PID_FILE="/tmp/recording_pid"
TIME_FILE="/tmp/recording_time"
AUDIO_MODULES_FILE="/tmp/recording_audio_modules"
KEEPALIVE_PID_FILE="/tmp/recording_keepalive_pid"
COMBINED_SINK_NAME="rec_combined_sink"
LOCKED_SAMPLE_RATE="${SCREENREC_LOCK_RATE:-48000}"
LOCKED_QUANTUM="${SCREENREC_LOCK_QUANTUM:-1024}"

# Print debug directly to terminal
debug_log() {
    if [ "${SCREENREC_DEBUG:-0}" = "1" ]; then
        echo "[$(date +%H:%M:%S) DEBUG] $*"
    fi
}

# Dependency checks (o motor gpu não precisa de pactl/wl-screenrec)
if [[ "${1:-}" == "--wl-screenrec" ]]; then
    if ! command -v "$REC_COMMAND" &> /dev/null || ! command -v pactl &> /dev/null; then
        notify-send -u critical "Recording System" "Dependências ausentes ($REC_COMMAND ou pactl)!" -i dialog-error
        exit 1
    fi
else
    command -v gpu-screen-recorder &> /dev/null || {
        notify-send -u critical "Recording System" "gpu-screen-recorder não encontrado!" -i dialog-error
        exit 1
    }
fi

mkdir -p "$SCREENREC_SAVE_DIR"

# Setup virtual null-sink and loopbacks for mic + system audio
setup_virtual_audio() {
    local mic_device="$1"
    local real_sink="$2"
    local system_monitor="${real_sink}.monitor"

    debug_log "Init virtual audio: mic=$mic_device | sink=$real_sink"
    if [ -z "$real_sink" ]; then return 1; fi

    rm -f "$AUDIO_MODULES_FILE"

    # 1. Create null-sink
    local null_sink_module_id
    null_sink_module_id=$(pactl load-module module-null-sink \
        sink_name="$COMBINED_SINK_NAME" \
        sink_properties=device.description="RecordingCombinedAudio" 2> /dev/null)

    if [ -z "$null_sink_module_id" ]; then return 1; fi
    echo "$null_sink_module_id" >> "$AUDIO_MODULES_FILE"

    # Force default sink back to real sink to prevent feedback loops
    pactl set-default-sink "$real_sink" 2> /dev/null

    # 2. Loopback mic to null-sink
    local loopback_mic_id
    loopback_mic_id=$(pactl load-module module-loopback \
        source="$mic_device" \
        sink="$COMBINED_SINK_NAME" \
        latency_msec=1 2> /dev/null)

    if [ -z "$loopback_mic_id" ]; then
        teardown_virtual_audio
        return 1
    fi
    echo "$loopback_mic_id" >> "$AUDIO_MODULES_FILE"

    # Prevent recursive loopback
    if [ "$system_monitor" = "${COMBINED_SINK_NAME}.monitor" ]; then
        teardown_virtual_audio
        return 1
    fi

    # 3. Loopback system audio to null-sink
    local loopback_sys_id
    loopback_sys_id=$(pactl load-module module-loopback \
        source="$system_monitor" \
        sink="$COMBINED_SINK_NAME" \
        latency_msec=1 2> /dev/null)

    if [ -z "$loopback_sys_id" ]; then
        teardown_virtual_audio
        return 1
    fi
    echo "$loopback_sys_id" >> "$AUDIO_MODULES_FILE"

    return 0
}

# Remove virtual audio modules
teardown_virtual_audio() {
    if [ -f "$AUDIO_MODULES_FILE" ]; then
        tac "$AUDIO_MODULES_FILE" | while read -r module_id; do
            [ -n "$module_id" ] && pactl unload-module "$module_id" 2> /dev/null
        done
        rm -f "$AUDIO_MODULES_FILE"
        debug_log "Virtual audio modules unloaded"
    fi
}

# Lock PipeWire rate/quantum to prevent renegotiation crashes during stream pause
lock_pipewire_rate() {
    if ! command -v pw-metadata &> /dev/null; then return 1; fi
    pw-metadata -n settings 0 clock.force-rate "$LOCKED_SAMPLE_RATE" 2> /dev/null
    pw-metadata -n settings 0 clock.force-quantum "$LOCKED_QUANTUM" 2> /dev/null
    debug_log "Locked rate=$LOCKED_SAMPLE_RATE, quantum=$LOCKED_QUANTUM"
}

unlock_pipewire_rate() {
    if command -v pw-metadata &> /dev/null; then
        pw-metadata -n settings 0 clock.force-rate 0 2> /dev/null
        pw-metadata -n settings 0 clock.force-quantum 0 2> /dev/null
        debug_log "Unlocked PipeWire rate and quantum"
    fi
}

# Prevent default sink from auto-suspending by feeding it silent data
start_keepalive_silence() {
    local real_sink="$1"
    if [ -z "$real_sink" ] || ! command -v pacat &> /dev/null; then return 1; fi

    (
        pacat --device="$real_sink" --raw --rate=48000 --channels=2 --format=s16le < /dev/zero &
        echo $! > "$KEEPALIVE_PID_FILE"
    ) 2> /dev/null
    sleep 0.05
    debug_log "Keepalive started on $real_sink"
}

stop_keepalive_silence() {
    if [ -f "$KEEPALIVE_PID_FILE" ]; then
        kill "$(cat "$KEEPALIVE_PID_FILE")" 2> /dev/null
        rm -f "$KEEPALIVE_PID_FILE"
        debug_log "Keepalive stopped"
    fi
}

cleanup_wl_audio() {
    teardown_virtual_audio
    stop_keepalive_silence
    unlock_pipewire_rate
}

stop_recording() {
    if [ -f "$PID_FILE" ]; then
        PID=$(cat "$PID_FILE")
        if [ -n "$PID" ] && kill -0 "$PID" 2> /dev/null; then
            kill -SIGINT "$PID" 2> /dev/null
            while ps -p "$PID" > /dev/null 2>&1; do sleep 0.1; done
        fi

        rm -f "$PID_FILE" "$TIME_FILE"
        cleanup_wl_audio

        notify-send -u normal "Recording System" "Saved Video" -i video-display
        debug_log "Recording stopped and saved"
    fi
}

# wl-screenrec aborta com 2+ monitores se não receber --output/--geometry:
# neste caso pergunta qual monitor gravar (a menos que REC_OPTS já defina um).
pick_output() {
    if [[ " $REC_OPTS " =~ [[:space:]](-o|--output|-g|--geometry)([[:space:]=]) ]]; then return 0; fi
    command -v wlr-randr > /dev/null 2>&1 && command -v jq > /dev/null 2>&1 || return 0

    local outs=()
    mapfile -t outs < <(wlr-randr --json 2> /dev/null | jq -r '.[] | select(.enabled) | .name')
    ((${#outs[@]} > 1)) || return 0

    local out
    out=$(printf '%s\n' "${outs[@]}" | rofi -dmenu -i -no-sort -only-match -p "Selecionar Monitor:")
    if [ -z "$out" ]; then exit 0; fi
    REC_OPTS="$REC_OPTS -o $out"
}

start_recording() {
    trap 'cleanup_wl_audio' EXIT INT TERM

    options="󰑊 Somente Som\n󰍬 Microfone e Som\n󰔊 Sem Som"
    chosen=$(echo -e "$options" | rofi -dmenu -i -no-sort -only-match -p "Selecionar Modo:")
    if [ -z "$chosen" ]; then exit 0; fi

    pick_output

    FILENAME="recording_$(date +%d%m%Y_%H%M%S).mp4"
    FILEPATH="$SCREENREC_SAVE_DIR/$FILENAME"

    # Get actual default sink BEFORE creating virtual ones
    REAL_SINK=$(pactl get-default-sink 2> /dev/null)
    if [ -z "$REAL_SINK" ]; then
        notify-send -u critical "Recording System" "Default sink not found!" -i dialog-error
        exit 1
    fi

    debug_log "Starting record mode: $chosen | Real sink: $REAL_SINK"

    case "$chosen" in
        *"Somente Som" | *"Only Sound")
            lock_pipewire_rate
            start_keepalive_silence "$REAL_SINK"
            # REC_COMMAND/REC_OPTS são listas de argumentos por design (env)
            # shellcheck disable=SC2086
            $REC_COMMAND $REC_OPTS --audio --audio-device "${REAL_SINK}.monitor" -f "$FILEPATH" &
            MSG="Recording: System Audio"
            ;;
        *"Microfone e Som" | *"Micro and Sound")
            # Filter for physical mics only
            AUDIO_DEVICE=$(pactl list short sources | awk '{print $2}' | grep -viE '\.monitor$' | rofi -dmenu -i -no-sort -only-match -p "Selecionar Microfone/Fonte:")
            if [ -z "$AUDIO_DEVICE" ]; then exit 0; fi

            lock_pipewire_rate
            start_keepalive_silence "$REAL_SINK"

            if ! setup_virtual_audio "$AUDIO_DEVICE" "$REAL_SINK"; then
                stop_keepalive_silence
                unlock_pipewire_rate
                exit 1
            fi

            # shellcheck disable=SC2086
            $REC_COMMAND $REC_OPTS --audio --audio-device "${COMBINED_SINK_NAME}.monitor" -f "$FILEPATH" &
            MSG="Recording: Mic + System Audio"
            ;;
        *"Sem Som" | *"No Sound")
            # shellcheck disable=SC2086
            $REC_COMMAND $REC_OPTS -f "$FILEPATH" &
            MSG="Gravando: Sem Som"
            ;;
    esac

    echo $! > "$PID_FILE"
    notify-send "Sistema de Gravação" "$MSG" -i video-display -t 1000

    # Timer loop
    SEC=0
    while [ -f "$PID_FILE" ] && ps -p "$(cat "$PID_FILE")" > /dev/null 2>&1; do
        MIN=$((SEC / 60))
        S=$((SEC % 60))
        printf "%02d:%02d" $MIN $S > "$TIME_FILE"
        sleep 1
        SEC=$((SEC + 1))
    done

    # Cleanup if wl-screenrec exits on its own
    rm -f "$PID_FILE" "$TIME_FILE"
    cleanup_wl_audio
}

# ============================================================
# gpu-screen-recorder (padrão)
# Usa os mesmos /tmp/recording_pid e /tmp/recording_time, então o
# módulo custom/recorder da waybar funciona igual para os dois motores.
# ============================================================
GPU_RECORD_DIR=${GPU_RECORD_DIR:-"$SCREENREC_SAVE_DIR/Recordings"}
# -w portal: funciona via xdg-desktop-portal (Niri/wlroots; sem precisar
# de cap_sys_admin no gsr-kms-server, exigido pelo modo -w screen/KMS).
# -fallback-cpu-encoding yes: fallback automático se VAAPI não estiver disponível.
# O seletor de fonte do portal está restrito a monitores em
# ~/.config/xdg-desktop-portal-wlr/config: gravar uma janela gera um vídeo
# maior que a janela, com ela centralizada e bordas pretas ao redor.
GPU_OPTS=${GPU_OPTS:-"-w portal -restore-portal-session yes -f 60 -q ultra -a default_output -fallback-cpu-encoding yes"}

# comm do kernel tem só 15 caracteres (-f daria falsos positivos)
gpu_recording_active() { pgrep -x gpu-screen-reco > /dev/null; }

gpu_stop_recording() {
    # Se a gravação for parada com o seletor do portal aberto, o rofi fica
    # órfão e o próximo seletor se recusa a abrir ("Rofi already running?").
    pkill -f 'rofi -dmenu.*Monitor para gravar:' 2> /dev/null

    # Para só a gravação desta sessão quando o PID está conhecido.
    local pid=""
    if [ -f "$PID_FILE" ]; then
        pid=$(cat "$PID_FILE" 2> /dev/null || true)
    fi
    if [ -n "$pid" ] && kill -0 "$pid" 2> /dev/null; then
        kill -INT "$pid" 2> /dev/null || true
    else
        pkill -x gpu-screen-reco 2> /dev/null || true
    fi
    sleep 0.5
    rm -f "$PID_FILE" "$TIME_FILE" /tmp/recording_seconds
    notify-send "Recording" "Gravação salva em $GPU_RECORD_DIR" -t 3000
}

gpu_start_recording() {
    local filename
    mkdir -p "$GPU_RECORD_DIR"
    filename="Screen_recording_$(date +"%d%m%Y_%H%M%S").mkv"
    notify-send "Recording" "Iniciada — SUPER+SHIFT+G para parar" -t 2000

    # shellcheck disable=SC2086
    setsid -f gpu-screen-recorder $GPU_OPTS -o "$GPU_RECORD_DIR/$filename" < /dev/null >> /tmp/gpu-screen-recorder.log 2>&1
    sleep 0.2
    local gsr_pid
    gsr_pid=$(pgrep -xn gpu-screen-reco 2> /dev/null || true)
    if [ -z "$gsr_pid" ]; then
        notify-send -u critical "Recording" "Falha ao iniciar gpu-screen-recorder (veja /tmp/gpu-screen-recorder.log)" -i dialog-error
        rm -f "$PID_FILE" "$TIME_FILE" /tmp/recording_seconds
        return 1
    fi

    echo "$gsr_pid" > "$PID_FILE"
    : > /tmp/recording_seconds
    setsid -f bash -c '
        pid="$1"
        while kill -0 "$pid" 2>/dev/null; do
            s=$(($(cat /tmp/recording_seconds 2>/dev/null || echo 0) + 1))
            echo "$s" > /tmp/recording_seconds
            printf "%02d:%02d" $((s / 60)) $((s % 60)) > /tmp/recording_time
            sleep 1
        done
        rm -f /tmp/recording_pid /tmp/recording_time /tmp/recording_seconds
    ' _ "$gsr_pid" > /dev/null 2>&1

    # Fica no foreground até a gravação terminar (ícone da waybar sai junto).
    # Se este script morrer (ex: reload da Waybar), a gravação continua.
    while kill -0 "$gsr_pid" 2> /dev/null; do sleep 1; done
    # Só limpa se o PID ativo ainda é o desta gravação.
    if [ "$(cat "$PID_FILE" 2> /dev/null || true)" = "$gsr_pid" ]; then
        rm -f "$PID_FILE" "$TIME_FILE" /tmp/recording_seconds
    fi
}

# ============================================================
# MAIN
# ============================================================

# O módulo custom/recorder da waybar chama este script ao clicar, então
# qualquer motor ativo é encerrado por aqui.
if gpu_recording_active; then
    gpu_stop_recording
    exit 0
fi

if [ -f "$PID_FILE" ]; then
    stop_recording
elif [[ "${1:-}" == "--wl-screenrec" ]]; then
    start_recording
else
    gpu_start_recording
fi
