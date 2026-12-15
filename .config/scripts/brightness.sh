#!/usr/bin/env bash
# brightness.sh — controla o brilho do painel via light (fallback: brightnessctl).
#
# O nível ajustado é salvo (light -O) e restaurado no login seguinte
# (light -I). Se ainda não houver nível salvo, aplica BRIGHTNESS_INIT (70%).
#
# Uso:
#   brightness.sh init      # login: restaura o último nível (ou 70% na 1ª vez)
#   brightness.sh up        # +BRIGHTNESS_STEP (padrão 10%)
#   brightness.sh down      # -BRIGHTNESS_STEP
#   brightness.sh max       # 100%
#   brightness.sh set 42    # nível exato, em %
#   brightness.sh get       # imprime o nível atual
set -u

STEP="${BRIGHTNESS_STEP:-10}"
INIT="${BRIGHTNESS_INIT:-70}"

have_light() { command -v light >/dev/null 2>&1; }
have_brightnessctl() { command -v brightnessctl >/dev/null 2>&1; }

save() { have_light && light -O >/dev/null 2>&1 || true; }

set_pct() {
    if have_light && light -S "$1" >/dev/null 2>&1; then
        save
        return 0
    fi
    have_brightnessctl && brightnessctl -q set "$1%" >/dev/null 2>&1
}

case "${1:-get}" in
    init)
        # Restaura o último nível ajustado; sem estado salvo, usa o padrão.
        if have_light && light -I >/dev/null 2>&1; then
            exit 0
        fi
        set_pct "$INIT"
        ;;
    up)
        if have_light && light -A "$STEP" >/dev/null 2>&1; then
            save
        else
            have_brightnessctl && brightnessctl -q set "${STEP}%+" >/dev/null 2>&1
        fi
        ;;
    down)
        if have_light && light -U "$STEP" >/dev/null 2>&1; then
            save
        else
            have_brightnessctl && brightnessctl -q set "${STEP}%-" >/dev/null 2>&1
        fi
        ;;
    max) set_pct 100 ;;
    set)
        if ! [[ "${2:-}" =~ ^[0-9]+$ ]]; then
            echo "uso: $0 set <0-100>" >&2
            exit 1
        fi
        set_pct "$2"
        ;;
    get)
        if have_light; then
            light -G 2>/dev/null | cut -d. -f1
        elif have_brightnessctl; then
            brightnessctl -m 2>/dev/null | cut -d, -f4 | tr -d '%'
        fi
        ;;
    *)
        echo "uso: $0 {init|up|down|max|set <0-100>|get}" >&2
        exit 1
        ;;
esac
