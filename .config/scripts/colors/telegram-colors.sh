#!/usr/bin/env bash
# Gera o tema do Telegram a partir da paleta atual do pywal.
#
# Este arquivo existe para o run-scripts.sh (que procura <app>-colors.sh).
# A implementação de verdade fica em wal-telegram, no mesmo diretório.
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
exec "$script_dir/wal-telegram" "$@"
