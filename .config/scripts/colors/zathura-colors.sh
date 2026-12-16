#!/bin/bash
# Gera o zathurarc (cores/fonte) a partir da paleta do pywal.

COLORS_FILE="$HOME/.cache/wal/colors.css"
ZATHURA_FILE=~/.config/zathura/zathurarc

# Usa a mesma fonte do resto do tema (state.env via cadroc_theme.sh).
THEME_LIB="$HOME/.config/scripts/cadroc_theme.sh"
if [ -f "$THEME_LIB" ]; then
    # shellcheck source=/dev/null
    . "$THEME_LIB"
fi
ZFONT="${FONT_FAMILY:-JetBrainsMono Nerd Font}"
ZSIZE="${FONT_SIZE:-12}"

if [ ! -f "$COLORS_FILE" ]; then
    echo "ERRO: sem paleta em $COLORS_FILE"
    echo "Gere uma com:"
    echo "  ~/.config/scripts/run-scripts.sh            # usa o wallpaper atual"
    echo "  ~/.config/scripts/run-scripts.sh <imagem>   # de um arquivo"
    echo "  (PALETTE_TOOL=wal volta ao pywal)"
    exit 1
fi

# Extrair cores do formato Pywal/CSS (--color0: #xxx;)
extract_color() {
    grep -- "--color$1:" "$COLORS_FILE" | head -1 | awk -F': ' '{print $2}' | tr -d '; '
}

# Extrair também background, foreground e cursor
background=$(grep -- "--background:" "$COLORS_FILE" | head -1 | awk -F': ' '{print $2}' | tr -d '; ')
foreground=$(grep -- "--foreground:" "$COLORS_FILE" | head -1 | awk -F': ' '{print $2}' | tr -d '; ')
cursor=$(grep -- "--cursor:" "$COLORS_FILE" | head -1 | awk -F': ' '{print $2}' | tr -d '; ')

# Extrair cores 0-15
color0=$(extract_color 0)
color1=$(extract_color 1)
color2=$(extract_color 2)
color3=$(extract_color 3)
color4=$(extract_color 4)
color5=$(extract_color 5)
color6=$(extract_color 6)
color7=$(extract_color 7)
color8=$(extract_color 8)
color9=$(extract_color 9)
color10=$(extract_color 10)
color11=$(extract_color 11)
color12=$(extract_color 12)
color13=$(extract_color 13)
color14=$(extract_color 14)
color15=$(extract_color 15)

# Limpar cores (remover colchetes, espaços e #)
clean_color() {
    echo "$1" | tr -d '[]# '
}

# Verificar se as cores foram extraídas
if [ -z "$color0" ]; then
    echo "ERRO: a paleta em $COLORS_FILE não tem cores utilizáveis."
    echo "Regere com: ~/.config/scripts/run-scripts.sh"
    exit 1
fi

mkdir -p "$(dirname "$ZATHURA_FILE")"

cat > "$ZATHURA_FILE" << EOF

set adjust-open "best-fit"

set pages-per-row 1

set scroll-page-aware "true"
set smooth-scroll "true"
set scroll-full-overlap 0.01
set scroll-step 100

set zoom-min 10
set guioptions "s"

set font "${ZFONT} ${ZSIZE}"
set default-bg "${color0}"
set default-fg "${color7}"

set statusbar-fg "${color7}"
set statusbar-bg "${color0}"

set inputbar-bg "${color0}"
set inputbar-fg "${color5}"

set highlight-color "${color2}80"
set highlight-active-color "${color4}80"

set recolor true
set recolor-lightcolor "${color7}"
set recolor-darkcolor "${color0}"
set recolor-reverse-video true
#set recolor-keephue true

set render-loading false
set scroll-step 50
unmap f
map f toggle_fullscreen
map [fullscreen] f toggle_fullscreen
EOF

pkill -SIGUSR1 -x zathura 2>/dev/null || true
