#!/usr/bin/env bash
# dnd-toggle.sh — liga/desliga o modo "não perturbe" do mako (SUPER,k).
set -u

if makoctl mode 2>/dev/null | grep -qx 'do-not-disturb'; then
    makoctl mode -r do-not-disturb >/dev/null 2>&1 || true
    notify-send -a "Notificações" "Não perturbe desligado" "As notificações voltaram." 2>/dev/null || true
else
    notify-send -a "Notificações" "Não perturbe ligado" "As notificações ficam ocultas até você desligar." 2>/dev/null || true
    makoctl mode -s do-not-disturb >/dev/null 2>&1 || true
fi
