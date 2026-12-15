#!/usr/bin/env bash
# =============================================================================
# imvu-launch.sh -- inicia o IMVU Classic (Wine) com renderizador compativel
# =============================================================================
# Ao abrir a Loja, o renderizador Direct3D do IMVU envia um comando de GPU que
# o driver amdgpu rejeita ("CS has been rejected", -14/EFAULT), derrubando o
# cliente (exit status 1). Usar OpenGL (ou Software) evita o problema.
#
# Este launcher garante a preferencia persistente
#   HKCU\Software\IMVU\graphicsRenderer
# antes de iniciar, para sobreviver a atualizacoes/reinstalacoes que limpem o
# registro. Se a preferencia ja existir como OpenGL/Software, ela e respeitada.
#
# Variaveis:
#   IMVU_RENDERER   renderizador desejado (padrao: OpenGL; use Software p/ CPU)
#   WINEPREFIX      prefixo Wine (padrao: ~/.wine)
#
# Uso: imvu-launch.sh [argumentos repassados ao IMVUQualityAgent.exe]
# =============================================================================

set -u

export WINEPREFIX="${WINEPREFIX:-$HOME/.wine}"

APP_DIR="$WINEPREFIX/drive_c/users/$USER/AppData/Roaming/IMVUClient"
EXE="C:\\users\\$USER\\AppData\\Roaming\\IMVUClient\\IMVUQualityAgent.exe"
REGKEY='HKCU\Software\IMVU\graphicsRenderer'
RENDERER="${IMVU_RENDERER:-OpenGL}"

# Le a preferencia atual (linha no formato "<nome>  REG_SZ  <valor>").
current="$(
    wine reg query "$REGKEY" /ve 2>/dev/null \
    | tr -d '\r' \
    | awk '/REG_SZ/ { print $NF; exit }'
)"

# Reaplica somente se estiver ausente ou presa no Direct3D (quebrado).
case "$current" in
    ""|Direct3D|D3D11|d3d11)
        if wine reg add "$REGKEY" /ve /t REG_SZ /d "$RENDERER" /f >/dev/null 2>&1; then
            printf 'imvu-launch: graphicsRenderer ajustado para %s\n' "$RENDERER" >&2
        else
            printf 'imvu-launch: AVISO: falha ao gravar graphicsRenderer\n' >&2
        fi
        ;;
esac

cd "$APP_DIR" || { printf 'imvu-launch: diretorio nao encontrado: %s\n' "$APP_DIR" >&2; exit 1; }
exec wine "$EXE" "$@"
