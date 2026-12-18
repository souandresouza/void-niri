#!/usr/bin/env bash
set -euo pipefail

# Screenshot no Niri/Wayland via grim + slurp (tela/monitor/região/janela/OCR/QR).
# A geometria da janela focada é obtida via `niri msg --json focused-window`.

BASE_DIR="$(xdg-user-dir PICTURES)/Screenshots"
DATE=$(date +%d-%m-%Y)
TIMESTAMP=$(date +%d%m%Y_%H%M%S)
DIR="$BASE_DIR/$DATE"

# Modelos do tesseract baixados fora do gerenciador de pacotes ficam aqui; se
# os pacotes tesseract-ocr-por/eng estiverem instalados, o script prefere
# /usr/share/tessdata.
TESSDATA_USER="$HOME/.local/share/tesseract/tessdata"

# No Void o binário do Tesseract é `tesseract-ocr` (o pacote `tesseract` é um
# jogo). Prefere o nome do Void e cai para `tesseract` em outras distros.
TESSERACT_BIN="$(command -v tesseract-ocr || command -v tesseract || true)"

detect_compositor() {
    if pgrep -x niri > /dev/null 2>&1; then
        echo "niri"
    else
        echo "unknown"
    fi
}

COMPOSITOR=$(detect_compositor)

get_window_geom() {
    case "$COMPOSITOR" in
        niri)
            command -v niri > /dev/null 2>&1 || return 1
            local resp
            resp=$(niri msg --json focused-window 2> /dev/null) || return 1
            [[ -n "$resp" && "$resp" != "null" ]] || return 1
            # niri fornece layout com pos/size no espaço do workspace/output.
            printf '%s' "$resp" | python3 -c '
import json, sys
d = json.load(sys.stdin)
if not d:
    sys.exit(1)
layout = d.get("layout") or {}
pos = layout.get("tile_pos_in_workspace_view") or layout.get("window_offset_in_tile") or [None, None]
size = layout.get("window_size") or layout.get("tile_size") or [None, None]
# fallback: alguns campos podem estar no topo dependendo da versão
x = pos[0] if pos and len(pos) > 0 else d.get("x")
y = pos[1] if pos and len(pos) > 1 else d.get("y")
w = size[0] if size and len(size) > 0 else d.get("width")
h = size[1] if size and len(size) > 1 else d.get("height")
if None in (x, y, w, h):
    sys.exit(1)
x, y, w, h = int(float(x)), int(float(y)), int(float(w)), int(float(h))
if w <= 0 or h <= 0:
    sys.exit(1)
print(f"{x},{y} {w}x{h}")
' 2> /dev/null
            ;;
        *)
            return 1
            ;;
    esac
}

usage() {
    echo "Uso: screenshot [all|monitor|region|window|annotate|ocr|qr]"
    exit 1
}

capture() {
    local mode="$1"
    shift
    MODE="$mode"
    FILE="$DIR/screenshot_${MODE}_${TIMESTAMP}.png"
    mkdir -p "$DIR"
    grim "$@" "$FILE"
}

capture_window_niri() {
    MODE="window"
    FILE="$DIR/screenshot_${MODE}_${TIMESTAMP}.png"
    mkdir -p "$DIR"

    # Nativo do Niri: captura a janela focada com geometria correta (inclusive
    # multi-monitor/escala), sem depender de coordenadas globais para o grim.
    niri msg action screenshot-window --write-to-disk true --path "$FILE" > /dev/null
}

notify_error() {
    notify-send -u critical "$1" "${2:-}"
}

ocr_langs() {
    local dir="$1"
    local lang available_lang
    local -a available=() chosen=()

    mapfile -t available < <("$TESSERACT_BIN" --list-langs --tessdata-dir "$dir" 2> /dev/null | tail -n +2)
    for lang in por eng; do
        for available_lang in "${available[@]}"; do
            if [[ "$available_lang" == "$lang" ]]; then
                chosen+=("$lang")
                break
            fi
        done
    done

    ((${#chosen[@]})) || return 1
    (
        IFS=+
        printf '%s' "${chosen[*]}"
    )
}

case "${1:-}" in
    all)
        capture all
        ;;
    monitor)
        MONITOR=$(slurp -o -f "%o") || exit 0
        [[ -n "$MONITOR" ]] || exit 0
        capture "$MONITOR" -o "$MONITOR"
        ;;
    region)
        GEOM=$(slurp) || exit 0
        [[ -n "$GEOM" ]] || exit 0
        capture region -g "$GEOM"
        ;;
    window)
        if [[ "$COMPOSITOR" == "niri" ]] && command -v niri > /dev/null 2>&1; then
            if capture_window_niri; then
                :
            else
                GEOM=$(get_window_geom || true)
                if [[ -z "${GEOM:-}" ]]; then
                    notify_error "Screenshot" "Não foi possível capturar a janela (Niri). Use 'region'."
                    exit 1
                fi
                capture window -g "$GEOM"
            fi
        else
            GEOM=$(get_window_geom || true)
            if [[ -z "${GEOM:-}" ]]; then
                notify_error "Screenshot" "Não foi possível obter a geometria da janela ($COMPOSITOR). Use 'region'."
                exit 1
            fi
            capture window -g "$GEOM"
        fi
        ;;
    annotate)
        MODE="annotate"
        GEOM=$(slurp) || exit 0
        [[ -n "$GEOM" ]] || exit 0
        command -v satty > /dev/null || {
            notify_error "Screenshot" "satty não encontrado (instale satty)"
            exit 1
        }
        FILE="$DIR/screenshot_${MODE}_${TIMESTAMP}.png"
        mkdir -p "$DIR"
        if grim -g "$GEOM" -t ppm - | satty --filename - --output-filename "$FILE"; then
            [[ -f "$FILE" ]] || exit 0
            wl-copy < "$FILE"
            notify-send -i "$FILE" "Screenshot Capturada" "$MODE • $(basename "$FILE")"
            echo "Salvo em: $FILE"
        else
            notify_error "Screenshot" "Falha ao abrir o satty"
            exit 1
        fi
        exit 0
        ;;
    ocr)
        MODE="ocr"
        GEOM=$(slurp) || exit 0
        [[ -n "$GEOM" ]] || exit 0
        [[ -n "$TESSERACT_BIN" ]] || {
            notify_error "OCR" "tesseract-ocr não encontrado (instale tesseract-ocr)"
            exit 1
        }

        OCR_LANG=""
        OCR_TESSDATA=""
        for tessdata_dir in /usr/share/tessdata "$TESSDATA_USER"; do
            [[ -d "$tessdata_dir" ]] || continue
            OCR_LANG="$(ocr_langs "$tessdata_dir" || true)"
            if [[ -n "$OCR_LANG" ]]; then
                OCR_TESSDATA="$tessdata_dir"
                break
            fi
        done

        if [[ -z "$OCR_LANG" ]]; then
            notify_error "OCR" "Nenhum modelo do tesseract encontrado (por/eng)."
            exit 1
        fi

        TMP_IMG="$(mktemp --suffix=.png)"
        grim -g "$GEOM" "$TMP_IMG"
        TEXT=$("$TESSERACT_BIN" "$TMP_IMG" stdout -l "$OCR_LANG" --tessdata-dir "$OCR_TESSDATA" 2> /dev/null || true)
        rm -f "$TMP_IMG"

        if [[ -n "${TEXT//[[:space:]]/}" ]]; then
            printf '%s' "$TEXT" | wl-copy
            notify-send "OCR" "Texto copiado para a área de transferência ($OCR_LANG)"
            echo "$TEXT"
        else
            notify-send "OCR" "Nenhum texto reconhecido"
        fi
        exit 0
        ;;
    qr)
        MODE="qr"
        GEOM=$(slurp) || exit 0
        [[ -n "$GEOM" ]] || exit 0
        command -v zbarimg > /dev/null || {
            notify_error "QR" "zbar/zbarimg não encontrado"
            exit 1
        }
        TMP_IMG="$(mktemp --suffix=.png)"
        grim -g "$GEOM" "$TMP_IMG"
        QR=$(zbarimg --quiet --raw "$TMP_IMG" 2> /dev/null || true)
        rm -f "$TMP_IMG"
        if [[ -n "${QR//[[:space:]]/}" ]]; then
            printf '%s' "$QR" | wl-copy
            notify-send "QR" "Conteúdo copiado para a área de transferência"
            echo "$QR"
        else
            notify-send "QR" "Nenhum QR/código detectado"
        fi
        exit 0
        ;;
    "" | -h | --help)
        usage
        ;;
    *)
        usage
        ;;
esac

# ========= COPY & NOTIFY =========
if [[ -f "${FILE:-}" ]]; then
    wl-copy < "$FILE"
    notify-send -i "$FILE" "Screenshot Capturada" "${MODE:-all} • $(basename "$FILE")"
    echo "Salvo em: $FILE"
else
    notify_error "Screenshot" "Falha ao capturar"
    exit 1
fi
