#!/bin/sh
# Gera colors.rasi do rofi a partir da paleta do pywal.
# Gera ~/.config/rofi/colors.rasi a partir da paleta do wallpaper (pywal).
# Chamado pelo run-scripts.sh.

COLORS_FILE="$HOME/.cache/wal/colors.css"
ROFI_DIR="$HOME/.config/rofi"
ROFI_FILE="$ROFI_DIR/colors.rasi"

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

color1=$(extract_color 1)
color4=$(extract_color 4)
color5=$(extract_color 5)
color6=$(extract_color 6)
color8=$(extract_color 8)
color14=$(extract_color 14)

# Limpar cores (remover #, espaços)
clean_color() {
    echo "$1" | tr -d '# '
}

# Mistura duas cores hex: mix_hex <cor-alvo> <cor-base> <percentual 0-100>
mix_hex() {
    awk -v a="$1" -v b="$2" -v p="$3" '
        function hex(s,   v, i, c) {
            sub(/^#/, "", s)
            v = 0
            for (i = 1; i <= length(s); i++) {
                c = index("0123456789abcdef", tolower(substr(s, i, 1))) - 1
                v = v * 16 + c
            }
            return v
        }
        BEGIN {
            a = tolower(a); b = tolower(b)
            sub(/^#/, "", a); sub(/^#/, "", b)
            out = ""
            for (i = 1; i <= 3; i++) {
                ca = hex(substr(a, (i - 1) * 2 + 1, 2))
                cb = hex(substr(b, (i - 1) * 2 + 1, 2))
                v = int((cb * (100 - p) + ca * p) / 100 + 0.5)
                if (v < 0) v = 0
                if (v > 255) v = 255
                out = out sprintf("%02x", v)
            }
            print "#" out
        }
    '
}

# Verificar se as cores foram extraídas
if [ -z "$background" ] || [ -z "$foreground" ] || [ -z "$color5" ]; then
    echo "ERRO: a paleta em $COLORS_FILE não tem cores utilizáveis."
    echo "Regere com: ~/.config/scripts/run-scripts.sh"
    exit 1
fi

bg=$(clean_color "$background")
fg=$(clean_color "$foreground")
surface=$(mix_hex "#${fg}" "#${bg}" 8)
surface_alt=$(mix_hex "#${fg}" "#${bg}" 14)
dim=$(clean_color "$color8")
accent=$(clean_color "$color5")
accent_alt=$(clean_color "$color6")
match=$(clean_color "$color14")
urgent=$(clean_color "$color1")
selected_bg=$(clean_color "$color4")
selected_fg="$bg"
border=$(clean_color "$color5")

mkdir -p "$ROFI_DIR"

cat > "$ROFI_FILE" << EOF
/* Gerado por ~/.config/scripts/colors/rofi-colors.sh a partir do wallpaper. */
/* NÃO EDITE MANUALMENTE — rode ~/.config/scripts/run-scripts.sh. */

* {
    bg: #${bg};
    surface: ${surface};
    surface-alt: ${surface_alt};
    fg: #${fg};
    dim: #${dim};
    accent: #${accent};
    accent-alt: #${accent_alt};
    match: #${match};
    urgent: #${urgent};
    selected-bg: #${selected_bg};
    selected-fg: #${selected_fg};
    border: #${border};
}
EOF

echo "✅ Cores do rofi atualizadas com base no wallpaper atual"
