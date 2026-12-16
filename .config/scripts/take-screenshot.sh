#!/bin/bash
# Captura uma região (grim+slurp) e abre no satty para anotar/salvar.
BASE_DIR="$(xdg-user-dir PICTURES)/Screenshots"

DATE=$(date +%d-%m-%Y)
TIMESTAMP=$(date +%d%m%Y_%H%M%S)
OUTPUT="$BASE_DIR/$DATE/screenshot_${TIMESTAMP}.png"

mkdir -p "$(dirname "$OUTPUT")"

if ! GEOMETRY=$(slurp -d 2>/dev/null); then
    notify-send "Screenshot cancelado" "Nenhuma região selecionada"
    exit 0
fi

if grim -g "$GEOMETRY" -t ppm - | satty --filename - --output-filename "$OUTPUT"; then
    notify-send "Screenshot salvo!" "📸 $OUTPUT"
else
    notify-send "Erro!" "Falha ao salvar screenshot" --urgency=critical
fi
