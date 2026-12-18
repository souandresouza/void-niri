#!/usr/bin/env bash
# =============================================================================
# validate-configs.sh -- valida configurações e scripts do void-niri
# =============================================================================
#
# Uso:
#   ./validate-configs.sh                  Valida as configs do repositório
#   ./validate-configs.sh --installed      Valida as configs instaladas (~/.config, /etc)
#   ./validate-configs.sh --config-dir DIR --etc-dir DIR [--home DIR]
#   ./validate-configs.sh --help
#
# Valida: Niri (niri validate + estrutura + spawns), Waybar JSONC/CSS, Rofi
# (estrutura e, se instalado, rofi -dump-config), greetd TOML, portais
# (Niri e wlr), autostart, sintaxe dos scripts e smoke tests --help.
# Retorna 1 se houver algum ERRO (avisos não falham).
# =============================================================================

set -u

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="$REPO_DIR/.config"
ETC_DIR="$REPO_DIR/etc"
HOME_DIR="${HOME:-}"

usage() {
    sed -n '2,17p' "${BASH_SOURCE[0]}" | sed 's/^# *//'
    exit 0
}

while (($#)); do
    case "$1" in
        --installed)
            CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"
            ETC_DIR="/etc"
            HOME_DIR="$HOME"
            ;;
        --config-dir)
            [[ $# -ge 2 ]] || {
                printf '[validate-configs] ERRO: --config-dir requer diretório\n' >&2
                exit 1
            }
            CONFIG_DIR="$2"
            shift
            ;;
        --etc-dir)
            [[ $# -ge 2 ]] || {
                printf '[validate-configs] ERRO: --etc-dir requer diretório\n' >&2
                exit 1
            }
            ETC_DIR="$2"
            shift
            ;;
        --home)
            [[ $# -ge 2 ]] || {
                printf '[validate-configs] ERRO: --home requer diretório\n' >&2
                exit 1
            }
            HOME_DIR="$2"
            shift
            ;;
        --help | -h) usage ;;
        *)
            printf '[validate-configs] ERRO: opção desconhecida: %s\n' "$1" >&2
            exit 1
            ;;
    esac
    shift
done

ERRORS=0
WARNINGS=0

ok() { printf '[OK] %s\n' "$*"; }
warn() {
    WARNINGS=$((WARNINGS + 1))
    printf '[AVISO] %s\n' "$*"
}
fail() {
    ERRORS=$((ERRORS + 1))
    printf '[ERRO] %s\n' "$*"
}

if ! command -v python3 > /dev/null 2>&1; then
    fail "python3 não encontrado (necessário para validação das configs)"
else
    VCFG_CONFIG_DIR="$CONFIG_DIR"
    VCFG_ETC_DIR="$ETC_DIR"
    VCFG_HOME="$HOME_DIR"
    VCFG_PY="$REPO_DIR/lib/validate-configs.py"
    # shellcheck source=lib/validate-configs.sh
    source "$REPO_DIR/lib/validate-configs.sh"
    validate_configs || true
fi

printf '\nResumo: %d erro(s), %d aviso(s).\n' "$ERRORS" "$WARNINGS"
[[ "$ERRORS" -eq 0 ]]
