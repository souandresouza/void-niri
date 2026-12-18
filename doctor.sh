#!/usr/bin/env bash
# =============================================================================
# doctor.sh -- diagnóstico do ambiente Niri / void-niri
# =============================================================================
#
# Uso:
#   ./doctor.sh            Diagnostica o ambiente atual
#   ./doctor.sh --help     Ajuda
#
# Verifica: comandos obrigatórios (tests/deps-manifest.tsv), config do Niri
# (niri validate), serviços runit habilitados/ativos, D-Bus de sessão,
# PipeWire (pactl info), portal configurado, executáveis usados em spawns do
# config.kdl e sincronização repo x ambiente instalado.
#
# Código de saída: 0 se nenhum ERRO (avisos são permitidos); 1 caso contrário.
#
# Variáveis de ambiente (testes):
#   VOID_NIRI_ROOT=<dir>          raiz para caminhos de sistema (/var/service, /etc)
#   VOID_NIRI_DEPS_MANIFEST=<f>   manifesto de dependências alternativo
# =============================================================================

set -u

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"
ROOT="${VOID_NIRI_ROOT:-}"
ROOT="${ROOT%/}"
MANIFEST="${VOID_NIRI_DEPS_MANIFEST:-$REPO_DIR/tests/deps-manifest.tsv}"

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

usage() {
    sed -n '2,20p' "${BASH_SOURCE[0]}" | sed 's/^# *//'
    exit 0
}

[[ "${1:-}" == "--help" || "${1:-}" == "-h" ]] && usage

rpath() { printf '%s%s' "$ROOT" "$1"; }

TMP_DIR="$(mktemp -d)"
cleanup() { rm -rf -- "$TMP_DIR"; }
trap cleanup EXIT

# 1. Comandos obrigatórios do manifesto de dependências.
missing_cmds=0
present_cmds=0
if [[ -f "$MANIFEST" ]]; then
    while IFS=$'\t' read -r cmd pkg required; do
        [[ -z "${cmd:-}" || "$cmd" == \#* ]] && continue
        [[ "${required:-1}" == "1" ]] || continue
        if command -v "$cmd" > /dev/null 2>&1; then
            present_cmds=$((present_cmds + 1))
        else
            missing_cmds=$((missing_cmds + 1))
            fail "comando ausente: $cmd (pacote: ${pkg:-?})"
        fi
    done < "$MANIFEST"
    if [[ "$missing_cmds" -eq 0 ]]; then
        ok "comandos obrigatórios presentes ($present_cmds verificados)"
    fi
else
    fail "manifesto de dependências não encontrado: $MANIFEST"
fi

# 2. Config do Niri e validação KDL.
NIRI_CONFIG="$CONFIG_DIR/niri/config.kdl"
if [[ -f "$NIRI_CONFIG" ]]; then
    ok "config do Niri: $NIRI_CONFIG"
    if command -v niri > /dev/null 2>&1; then
        if niri validate -c "$NIRI_CONFIG" > "$TMP_DIR/niri-validate.log" 2>&1; then
            ok "config do Niri válida (niri validate)"
        else
            fail "config do Niri inválida (veja: niri validate -c $NIRI_CONFIG)"
        fi
    else
        warn "niri não encontrado; validação de config pulada"
    fi
else
    fail "config do Niri ausente: $NIRI_CONFIG (rode ./deploy.sh)"
fi

# 3. Serviços runit.
for svc in dbus greetd elogind polkitd NetworkManager; do
    link="$(rpath "/var/service/$svc")"
    if [[ -L "$link" || -d "$link" ]]; then
        if [[ -z "$ROOT" ]] && command -v sv > /dev/null 2>&1; then
            svc_status="$(sv status "$svc" 2>&1 || true)"
            case "$svc_status" in
                run:*) ok "serviço $svc: ativo" ;;
                *) warn "serviço $svc: habilitado mas não ativo ($svc_status)" ;;
            esac
        else
            ok "serviço $svc: habilitado"
        fi
    else
        fail "serviço $svc não habilitado: /var/service/$svc ausente"
    fi
done

# 4. D-Bus de sessão / PipeWire.
if [[ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]]; then
    ok "D-Bus de sessão presente"
else
    warn "DBUS_SESSION_BUS_ADDRESS vazio (fora da sessão Niri?)"
fi

if command -v pactl > /dev/null 2>&1; then
    if pactl info > /dev/null 2>&1; then
        ok "PipeWire/PulseAudio respondendo (pactl info)"
    else
        warn "PipeWire/PulseAudio não respondeu (pactl info)"
    fi
else
    fail "pactl ausente (pacote pulseaudio-utils ou pipewire-pulse)"
fi

# 5. Portal do Niri.
PORTAL_CONF="$(rpath /etc/xdg/xdg-desktop-portal/niri-portals.conf)"
if [[ -f "$PORTAL_CONF" ]]; then
    if grep -q '^\[preferred\]' "$PORTAL_CONF"; then
        ok "portal configurado: $PORTAL_CONF"
    else
        fail "portal sem seção [preferred]: $PORTAL_CONF"
    fi
else
    fail "portal do Niri ausente: $PORTAL_CONF (rode sudo ./setup-root-void.sh)"
fi

# 6. Executáveis referenciados por spawn/spawn-sh no config.kdl.
if [[ -f "$NIRI_CONFIG" ]]; then
    SPAWNS="$TMP_DIR/spawns"
    awk '
        {
            line = $0
            if (line ~ /^[[:space:]]*\/\//) next
            if (match(line, /spawn(-sh)?(-at-startup)?[[:space:]]+"/)) {
                rest = substr(line, RSTART + RLENGTH)
                if (match(rest, /^[^"]+/)) print substr(rest, 1, RLENGTH)
            }
        }
    ' "$NIRI_CONFIG" > "$SPAWNS"

    SEEN="$TMP_DIR/seen"
    : > "$SEEN"
    spawn_checked=0
    while IFS= read -r raw; do
        [[ -n "$raw" ]] || continue
        first="${raw%% *}"
        # shellcheck disable=SC2088  # '~/' é prefixo literal do config.kdl
        tilde_prefix='~/'
        if [[ "$first" == "$tilde_prefix"* ]]; then
            first="$HOME/${first#"$tilde_prefix"}"
        fi
        if grep -qxF -- "$first" "$SEEN"; then
            continue
        fi
        printf '%s\n' "$first" >> "$SEEN"
        spawn_checked=$((spawn_checked + 1))

        case "$first" in
            /*)
                if [[ -x "$first" ]]; then
                    :
                elif [[ "$first" == "$HOME/.config/"* ]]; then
                    fail "atalho aponta para script ausente/não executável: $first"
                else
                    warn "atalho aponta para executável ausente: $first"
                fi
                ;;
            *)
                if ! command -v "$first" > /dev/null 2>&1; then
                    warn "comando de atalho ausente no PATH: $first"
                fi
                ;;
        esac
    done < "$SPAWNS"
    ok "atalhos verificados: $spawn_checked comandos/scripts"
fi

# 7. Divergência entre repositório e ambiente instalado (amostra principal).
drift_found=0
missing_installed=0

check_drift() {
    local repo_rel="$1" installed="$2"
    local src="$REPO_DIR/$repo_rel"
    [[ -f "$src" ]] || return 0
    if [[ ! -f "$installed" ]]; then
        missing_installed=$((missing_installed + 1))
        fail "arquivo instalado ausente: $installed (rode ./deploy.sh)"
    elif ! cmp -s -- "$src" "$installed"; then
        drift_found=$((drift_found + 1))
        warn "divergência repo x instalado: $installed (deploy ou --pull)"
    fi
}

check_drift ".bashrc" "$HOME/.bashrc"
check_drift ".config/niri/config.kdl" "$CONFIG_DIR/niri/config.kdl"
check_drift ".config/waybar/config.jsonc" "$CONFIG_DIR/waybar/config.jsonc"
check_drift ".config/scripts/lock.sh" "$CONFIG_DIR/scripts/lock.sh"
check_drift ".config/niri/scripts/screenshot.sh" "$CONFIG_DIR/niri/scripts/screenshot.sh"
if [[ "$drift_found" -eq 0 && "$missing_installed" -eq 0 ]]; then
    ok "arquivos principais sincronizados com o repositório"
fi

printf '\nResumo: %d erro(s), %d aviso(s).\n' "$ERRORS" "$WARNINGS"
[[ "$ERRORS" -eq 0 ]]
