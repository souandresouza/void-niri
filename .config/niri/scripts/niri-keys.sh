#!/usr/bin/env bash
# Lista os atalhos do config.kdl do Niri em um menu (rofi/fuzzel).
# Heurística simples: extrai linhas que parecem "Mod+... { ... }" ou "Super+...".

set -euo pipefail

CONFIG="$HOME/.config/niri/config.kdl"

awk '
  /^[[:space:]]*\/\// { next }
  /hotkey-overlay-title=/ {
    line=$0
    gsub(/^[[:space:]]+/, "", line)
    gsub(/[[:space:]]+hotkey-overlay-title="[^"]*"/, "", line)
    print line
    next
  }
  /^[[:space:]]*(Mod|Super|Alt|Ctrl|Shift|XF86|Print)[^ {]*[[:space:]]*\{/ {
    line=$0
    gsub(/^[[:space:]]+/, "", line)
    print line
  }
' "$CONFIG" | sed 's/[[:space:]]\+/ /g' | rofi -dmenu -i -no-sort -p " Atalhos " -lines 30
