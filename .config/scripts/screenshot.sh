#!/usr/bin/env bash
# Captura de tela com grim+slurp (área/janela/full) e salva em ~/Imagens/Screenshots.
set -euo pipefail

# ========= CONFIG =========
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

# ========= DETECT COMPOSITOR =========
detect_compositor() {
  if pgrep -x niri >/dev/null 2>&1; then
    echo "niri"
  else
    echo "unknown"
  fi
}

COMPOSITOR=$(detect_compositor)

# ========= GET ACTIVE WINDOW GEOMETRY =========
# Niri: usa IPC JSON (`niri msg --json focused-window`).
get_window_geom() {
  case "$COMPOSITOR" in
    niri)
      command -v niri >/dev/null 2>&1 || return 1
      local resp
      resp=$(niri msg --json focused-window 2>/dev/null) || return 1
      [[ -n "$resp" && "$resp" != "null" ]] || return 1
      printf '%s' "$resp" | python3 -c '
import json, sys
d = json.load(sys.stdin)
if not d:
    sys.exit(1)
layout = d.get("layout") or {}
pos = layout.get("tile_pos_in_workspace_view") or layout.get("window_offset_in_tile") or [None, None]
size = layout.get("window_size") or layout.get("tile_size") or [None, None]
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
' 2>/dev/null
      ;;
    *)
      return 1
      ;;
  esac
}

# ========= HELP =========
usage() {
  echo "Uso: screenshot [all|monitor|region|window|annotate|ocr|qr]"
  exit 1
}

# ========= HELPERS =========
# Captura para arquivo e define MODE/FILE. A pasta do dia só é criada quando
# existe uma imagem para salvar (OCR/QR não criam pasta vazia).
capture() {
  local mode="$1"
  shift

  MODE="$mode"
  FILE="$DIR/screenshot_${MODE}_${TIMESTAMP}.png"
  mkdir -p "$DIR"
  grim "$@" "$FILE"
}

notify_error() {
  notify-send -u critical "$1" "${2:-}"
}

# Idiomas disponíveis em um diretório de dados do tesseract, na ordem de
# preferência deste script (português + inglês).
ocr_langs() {
  local dir="$1"
  local lang available_lang
  local -a available=() chosen=()

  mapfile -t available < <("$TESSERACT_BIN" --list-langs --tessdata-dir "$dir" 2>/dev/null | tail -n +2)
  for lang in por eng; do
    for available_lang in "${available[@]}"; do
      if [[ "$available_lang" == "$lang" ]]; then
        chosen+=("$lang")
        break
      fi
    done
  done

  ((${#chosen[@]})) || return 1
  (IFS=+; printf '%s' "${chosen[*]}")
}

# ========= MODES =========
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
    GEOM=$(get_window_geom || true)

    if [[ -z "${GEOM:-}" ]]; then
      notify-send "Screenshot" "Erro ao obter janela ($COMPOSITOR)"
      exit 1
    fi

    capture window -g "$GEOM"
    ;;

  annotate)
    MODE="annotate"
    GEOM=$(slurp) || exit 0
    [[ -n "$GEOM" ]] || exit 0

    command -v satty >/dev/null || {
      notify_error "Screenshot" "satty não encontrado (instale satty)"
      exit 1
    }

    FILE="$DIR/screenshot_${MODE}_${TIMESTAMP}.png"
    mkdir -p "$DIR"

    if grim -g "$GEOM" -t ppm - | satty --filename - --output-filename "$FILE"; then
      # Satty pode ser fechado sem salvar: nada a copiar/notificar.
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

    LANGS="${OCR_LANGS:-}"
    TESSDATA_ARGS=()
    if [[ -z "$LANGS" ]]; then
      if LANGS=$(ocr_langs /usr/share/tessdata); then
        :
      elif LANGS=$(ocr_langs "$TESSDATA_USER"); then
        TESSDATA_ARGS=(--tessdata-dir "$TESSDATA_USER")
      else
        notify_error "OCR" "Sem modelos do tesseract (instale tesseract-ocr-por e tesseract-ocr-eng)"
        exit 1
      fi
    fi

    RESULT=$(grim -g "$GEOM" - | "$TESSERACT_BIN" stdin stdout \
      --oem 1 --psm 6 -l "$LANGS" "${TESSDATA_ARGS[@]}" \
      -c preserve_interword_spaces=1 2>/dev/null) || true

    # Remove só espaços nas pontas; quebras de linha internas são preservadas.
    RESULT="${RESULT#"${RESULT%%[![:space:]]*}"}"
    RESULT="${RESULT%"${RESULT##*[![:space:]]}"}"

    [[ -n "$RESULT" ]] || {
      notify_error "OCR" "Nenhum texto encontrado na região"
      exit 1
    }

    printf '%s' "$RESULT" | wl-copy
    notify-send "OCR" "Texto copiado para a área de transferência"
    exit 0
    ;;

  qr)
    MODE="qr"
    GEOM=$(slurp) || exit 0
    [[ -n "$GEOM" ]] || exit 0

    command -v zbarimg >/dev/null || {
      notify_error "QR" "zbarimg não encontrado (instale zbar)"
      exit 1
    }

    RESULT=$(grim -g "$GEOM" - | zbarimg -q --raw -Sdisable -Sqrcode.enable - 2>/dev/null) || true

    [[ -n "$RESULT" ]] || {
      notify_error "QR" "Nenhum QR code encontrado na região"
      exit 1
    }

    # QR pode carregar segredo (otpauth://, tokens): não exibe o conteúdo e
    # marca a cópia como sensível.
    printf '%s' "$RESULT" | wl-copy --sensitive
    notify-send "QR" "Conteúdo copiado para a área de transferência"
    exit 0
    ;;

  *)
    usage
    ;;
esac

# ========= COPY =========
wl-copy < "$FILE"

# ========= FEEDBACK (SwayNC Thumbnail) =========
# O SwayNC processa nativamente o parâmetro -i como a prévia lateral se receber o caminho absoluto.
FILENAME=$(basename "$FILE")
notify-send -i "$FILE" "Screenshot Capturada" "$MODE • $FILENAME"
echo "Salvo em: $FILE"
