#!/usr/bin/env bash
# =============================================================================
# detect-monitors.sh -- mostra/lista saídas para configurar monitores no Niri.
# =============================================================================
#
# Uso:
#   detect-monitors.sh            Mostra as saídas detectadas (niri msg outputs)
#   detect-monitors.sh --write    Grava um snippet em ~/.config/niri/outputs.kdl
#
# Depois de gravar, inclua/ajuste no ~/.config/niri/config.kdl e o Niri recarrega.
# =============================================================================

set -euo pipefail

OUT_CONF="${OUT_CONF:-$HOME/.config/niri/outputs.kdl}"

WRITE=0
case "${1:-}" in
    --write) WRITE=1 ;;
    --help|-h)
        sed -n '2,14p' "${BASH_SOURCE[0]}" | sed 's/^#//'
        exit 0
        ;;
    "") ;;
    *) echo "Opção desconhecida: $1 (use --help)" >&2; exit 1 ;;
esac

if command -v niri >/dev/null 2>&1 && pgrep -x niri >/dev/null 2>&1; then
    out="$(niri msg outputs 2>/dev/null || true)"
    if [[ -z "$out" ]]; then
        echo "erro: não foi possível obter saídas do niri" >&2
        exit 1
    fi
    if [[ "$WRITE" -eq 0 ]]; then
        printf '%s\n' "$out"
        printf '\n# Dica: copie os blocos "output \"...\" { ... }" para ~/.config/niri/config.kdl\n'
        exit 0
    fi
    {
        printf '// outputs.kdl -- gerado por detect-monitors.sh em %s.\n' "$(date '+%Y-%m-%d %H:%M')"
        printf '// Revise e inclua no config.kdl (o niri hot-recarrega ao salvar).\n\n'
        printf '%s\n' "$out"
    } > "$OUT_CONF"
    echo "Gravado em: $OUT_CONF" >&2
    echo "Revise e inclua no ~/.config/niri/config.kdl" >&2
    exit 0
fi

# Fallback fora da sessão niri: lista via wlr-randr se disponível.
if command -v wlr-randr >/dev/null 2>&1; then
    wlr-randr
    echo "" 
    echo "# Fora de uma sessão niri; rode dentro do niri para obter 'niri msg outputs'." >&2
    exit 0
fi

echo "erro: niri não está rodando e wlr-randr não encontrado" >&2
exit 1
