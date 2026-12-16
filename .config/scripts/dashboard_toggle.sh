#!/bin/bash
# Alterna o painel dashboard em uma janela flutuante do kitty.
pkill -f dashboard.sh || kitty --app-id=dashboard -e bash "$HOME/.config/scripts/dashboard.sh"
