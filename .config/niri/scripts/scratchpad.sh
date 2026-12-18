#!/usr/bin/env bash
# Scratchpad simples para Niri (mostra/oculta app por app-id).
#
# Estratégia: marca a janela focada como "scratchpad" via arquivo de estado
# (ID da janela) e move/mostra usando workspaces nomeados.
# Requer `niri msg --json` funcionando na sessão niri.
#
# Limitação: implementação minimalista (1 janela). Pode ser trocada depois por
# niri-scratchpad (github.com/gvolpe/niri-scratchpad) se quiser algo mais robusto.

set -euo pipefail

STATE_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/niri-scratchpad"
STATE_FILE="$STATE_DIR/window_id"
SCRATCH_WS="scratch"

mkdir -p "$STATE_DIR"

need() { command -v "$1" > /dev/null 2>&1 || {
    echo "faltando: $1" >&2
    exit 1
}; }
need niri
need jq

focused_id() {
    niri msg --json focused-window | jq -r '.id // empty'
}

focused_ws() {
    niri msg --json workspaces | jq -r '.[] | select(.is_focused==true) | .id' | head -n1
}

save_id() { printf '%s\n' "$1" > "$STATE_FILE"; }
load_id() { [[ -f "$STATE_FILE" ]] && cat "$STATE_FILE" || true; }
clear_id() { rm -f "$STATE_FILE"; }

window_exists() {
    local id="$1"
    [[ -n "$id" ]] || return 1
    niri msg --json windows | jq -e --argjson id "$id" '.[] | select(.id==$id)' > /dev/null 2>&1
}

show_window() {
    local id="$1"
    local ws="$2"
    # Traz a janela para o workspace focado e foca.
    niri msg action focus-window --id "$id" > /dev/null 2>&1 || true
    niri msg action move-window-to-workspace --id "$id" "$ws" > /dev/null 2>&1 ||
        niri msg action move-window-to-workspace "$ws" > /dev/null 2>&1 || true
    niri msg action focus-window --id "$id" > /dev/null 2>&1 || true
}

hide_window() {
    local id="$1"
    # Garante workspace scratch (nomeado) e move a janela pra lá.
    niri msg action focus-window --id "$id" > /dev/null 2>&1 || true
    niri msg action move-window-to-workspace "$SCRATCH_WS" > /dev/null 2>&1 || true
}

toggle() {
    local cur ws saved
    cur=$(focused_id)
    ws=$(focused_ws)
    saved=$(load_id)

    if [[ -n "$saved" ]] && window_exists "$saved"; then
        # Se a janela salva já está focada, esconde.
        if [[ "$cur" == "$saved" ]]; then
            hide_window "$saved"
            exit 0
        fi
        # Se está escondida/em outro lugar, mostra no workspace atual.
        show_window "$saved" "$ws"
        exit 0
    fi

    # Sem scratchpad salvo: usa a janela focada atual como scratchpad e esconde.
    if [[ -n "$cur" ]]; then
        save_id "$cur"
        hide_window "$cur"
        exit 0
    fi

    echo "Nenhuma janela focada para usar como scratchpad." >&2
    exit 1
}

case "${1:-toggle}" in
    toggle) toggle ;;
    show)
        ws=$(focused_ws)
        saved=$(load_id)
        [[ -n "$saved" ]] && window_exists "$saved" && show_window "$saved" "$ws"
        ;;
    hide)
        saved=$(load_id)
        [[ -n "$saved" ]] && window_exists "$saved" && hide_window "$saved"
        ;;
    clear) clear_id ;;
    *)
        echo "Uso: $0 {toggle|show|hide|clear}" >&2
        exit 2
        ;;
esac
