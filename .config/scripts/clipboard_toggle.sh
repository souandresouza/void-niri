#!/bin/bash
# Alterna o seletor de clipboard (clipboard.sh) em uma janela flutuante do kitty.
pkill -f clipboard.sh || kitty --app-id=clipboard -e bash "$HOME/.config/scripts/clipboard.sh"
