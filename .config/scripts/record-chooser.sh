#!/usr/bin/env bash
# record-chooser.sh — seletor de fonte do ScreenCast restrito a monitores.
#
# O xdg-desktop-portal-wlr manda no stdin uma linha por fonte disponível
# ("Monitor: ..." e "Window: ..."). Se o usuário grava uma janela, o vídeo sai
# maior que a janela, com ela centralizada e bordas pretas ao redor. Aqui só os
# monitores são listados, então a gravação é sempre do monitor inteiro.
#
# Configurado em ~/.config/xdg-desktop-portal-wlr/config.
set -u

# Se um rofi anterior foi morto à força, o pidfile fica órfão e o próximo
# seletor se recusa a abrir ("Rofi already running?"). Remove só se o PID
# não existir mais.
pidfile="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/rofi.pid"
if [[ -f "$pidfile" ]] && ! kill -0 "$(cat "$pidfile" 2>/dev/null)" 2>/dev/null; then
    rm -f "$pidfile"
fi

grep '^Monitor: ' | rofi -dmenu -i -no-sort -p 'Monitor para gravar:'
