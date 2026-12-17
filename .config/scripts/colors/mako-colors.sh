#!/bin/sh
# Atualiza as cores do mako a partir da paleta gerada pelo pywal.
# Preserva a estrutura do config (apenas substitui cores).

COLORS_FILE="$HOME/.cache/wal/colors.css"
MAKO_FILE="$HOME/.config/mako/config"

if [ ! -f "$COLORS_FILE" ]; then
    echo "ERRO: Arquivo $COLORS_FILE não encontrado!"
    exit 1
fi

if [ ! -f "$MAKO_FILE" ]; then
    echo "ERRO: Config do mako não encontrada: $MAKO_FILE"
    exit 1
fi

# Extrair cores do formato Pywal/CSS (--color0: #xxx;)
extract_color() {
    grep -- "--color$1:" "$COLORS_FILE" | head -1 | awk -F': ' '{print $2}' | tr -d '; '
}

background=$(grep -- "--background:" "$COLORS_FILE" | head -1 | awk -F': ' '{print $2}' | tr -d '; ')
foreground=$(grep -- "--foreground:" "$COLORS_FILE" | head -1 | awk -F': ' '{print $2}' | tr -d '; ')

color0=$(extract_color 0)
color1=$(extract_color 1)
color7=$(extract_color 7)

clean_color() {
    echo "$1" | tr -d '[]# '
}

if [ -z "$color0" ] || [ -z "$color1" ] || [ -z "$color7" ]; then
    echo "ERRO: paleta incompleta em $COLORS_FILE"
    exit 1
fi

# Substitui apenas linhas de cor, preservando o resto do config.
sed -i \
    -e "s/^background-color=.*/background-color=${color0}/" \
    -e "s/^text-color=.*/text-color=${color7}/" \
    -e "s/^border-color=.*/border-color=${color1}/" \
    "$MAKO_FILE"

echo "✅ Cores do mako atualizadas em $MAKO_FILE"

# Recarrega o mako
if command -v makoctl >/dev/null 2>&1; then
    makoctl reload >/dev/null 2>&1 || true
fi
