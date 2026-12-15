#!/usr/bin/env bash
# =============================================================================
# default-dark.sh -- gera o wallpaper padrão do setup
# =============================================================================
#
# Cria um fundo escuro com brilhos radiais suaves em tons de roxo/magenta:
# base #100E16, um brilho amplo #381848, violeta #9727A3 no canto inferior
# direito, roxo #5A1D60 no superior esquerdo e um acento magenta #CA45D0.
# O pywal extrai a paleta dessa imagem, então as cores dos apps acompanham
# o wallpaper. A imagem é gerada só com gradientes do ImageMagick, sem
# depender de arte de terceiros, e por isso pode ser versionada no repo.
#
# Uso:
#   ./default-dark.sh              # gera ~/.config/wallpapers/default-dark.png
#   ./default-dark.sh saida.png    # gera em outro caminho
#
# Requer ImageMagick (magick ou convert).

set -euo pipefail

OUT="${1:-$HOME/.config/wallpapers/default-dark.png}"
mkdir -p "$(dirname "$OUT")"

if command -v magick >/dev/null 2>&1; then
    IM=magick
elif command -v convert >/dev/null 2>&1; then
    IM=convert
else
    echo "erro: ImageMagick não encontrado (magick/convert)" >&2
    exit 1
fi

"$IM" -size 1920x1080 xc:'#100E16' \
    \( -size 2400x2400 radial-gradient:'#381848'-'#000000' -evaluate multiply 0.40 \) \
    -geometry +160+120 -compose screen -composite \
    \( -size 1500x1500 radial-gradient:'#9727A3'-'#000000' \) \
    -geometry +1050+420 -compose screen -composite \
    \( -size 1300x1300 radial-gradient:'#5A1D60'-'#000000' \) \
    -geometry -300-260 -compose screen -composite \
    \( -size 900x900 radial-gradient:'#CA45D0'-'#000000' \) \
    -geometry +1300+680 -compose screen -composite \
    -blur 0x35 -depth 8 -colorspace sRGB "$OUT"

echo "wallpaper gerado: $OUT"
