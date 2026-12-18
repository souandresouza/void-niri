#!/usr/bin/env bash
# =============================================================================
# check.sh -- valida sintaxe, estilo, dependências e manifest do void-niri
# =============================================================================
#
# Uso:
#   ./check.sh                  Sintaxe de todos os scripts (sh -n / bash -n)
#   ./check.sh --shellcheck     ShellCheck em todos os scripts (severidade warning)
#   ./check.sh --shfmt          Verifica formatação de todos os scripts (shfmt -d)
#   ./check.sh --deps           Verifica comandos usados pelo ambiente
#   ./check.sh --deps-manifest  Valida manifest de dependências x pacotes XBPS
#   ./check.sh --docs           Verifica atalhos do README x config.kdl
#   ./check.sh --configs        Valida configs de apps e smoke tests dos scripts
#   ./check.sh --all            Tudo acima

set -u

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FAILED=0
USE_SHELLCHECK=0
CHECK_SH_FMT=0
CHECK_DEPS=0
CHECK_MANIFEST=0
CHECK_DOCS=0
CHECK_CONFIGS=0

while (($#)); do
    case "$1" in
        --shellcheck) USE_SHELLCHECK=1 ;;
        --shfmt) CHECK_SH_FMT=1 ;;
        --deps) CHECK_DEPS=1 ;;
        --deps-manifest) CHECK_MANIFEST=1 ;;
        --docs) CHECK_DOCS=1 ;;
        --configs) CHECK_CONFIGS=1 ;;
        --all)
            USE_SHELLCHECK=1
            CHECK_SH_FMT=1
            CHECK_DEPS=1
            CHECK_MANIFEST=1
            CHECK_DOCS=1
            CHECK_CONFIGS=1
            ;;
        --help | -h)
            sed -n '2,15p' "${BASH_SOURCE[0]}" | sed 's/^#//'
            exit 0
            ;;
        *)
            printf 'Opção desconhecida: %s\n' "$1" >&2
            exit 1
            ;;
    esac
    shift
done

# Coleta todos os scripts shell do repositório (uma vez).
SCRIPTS=()
while IFS= read -r -d '' f; do
    SCRIPTS+=("$f")
done < <(find "$REPO_DIR" -name "*.sh" -not -path "*/.git/*" -print0 | sort -z)

if [[ "$CHECK_DEPS" -eq 1 ]]; then
    # Comandos exigidos pela sessão (devem estar no void_install_pkgs.txt).
    # Stack de login: greetd + tuigreet (o ajuste de sistema é feito por setup-root-void.sh).
    REQUIRED=(
        niri waybar mako rofi swaybg swayidle swaylock
        grim slurp wl-copy wl-paste cliphist jq wlr-randr rsync notify-send
        kitty wlsunset greetd tuigreet dbus-run-session
    )
    # Opcionais (úteis, mas não bloqueiam a sessão).
    OPTIONAL=(wal magick tesseract-ocr wtype sddm)

    printf 'Dependências obrigatórias:\n'
    for cmd in "${REQUIRED[@]}"; do
        if command -v "$cmd" > /dev/null 2>&1; then
            printf '  ok       %s\n' "$cmd"
        else
            printf '  FALTANDO %s\n' "$cmd"
            FAILED=1
        fi
    done

    printf 'Opcionais:\n'
    for cmd in "${OPTIONAL[@]}"; do
        if command -v "$cmd" > /dev/null 2>&1; then
            printf '  ok       %s\n' "$cmd"
        else
            printf '  ausente  %s\n' "$cmd"
        fi
    done
fi

if [[ "$CHECK_MANIFEST" -eq 1 ]]; then
    manifest="$REPO_DIR/tests/deps-manifest.tsv"
    pkgs="$REPO_DIR/void_install_pkgs.txt"
    if [[ ! -f "$manifest" ]]; then
        printf 'ERRO: manifest não encontrado: %s\n' "$manifest" >&2
        FAILED=1
    elif [[ ! -f "$pkgs" ]]; then
        printf 'ERRO: lista de pacotes não encontrada: %s\n' "$pkgs" >&2
        FAILED=1
    else
        printf 'Manifest de dependências (obrigatórias x void_install_pkgs.txt):\n'
        while IFS=$'\t' read -r cmd pkg required; do
            [[ -z "${cmd:-}" || "$cmd" == \#* ]] && continue
            [[ "${required:-1}" == "1" ]] || continue
            if grep -qxF "$pkg" "$pkgs"; then
                printf '  ok       %-20s -> %s\n' "$cmd" "$pkg"
            else
                printf '  FALTANDO %-20s -> %s (ausente em void_install_pkgs.txt)\n' "$cmd" "$pkg"
                FAILED=1
            fi
        done < "$manifest"

        if [[ -d "$REPO_DIR/profiles" ]]; then
            printf 'Perfis de instalação (profiles/):\n'
            for pdir in "$REPO_DIR"/profiles/*/; do
                [[ -d "$pdir" ]] || continue
                pname="$(basename "${pdir%/}")"
                profile_ok=1
                for pfile in "$pdir/packages.txt" "$pdir/extra-packages.txt"; do
                    [[ -f "$pfile" ]] || continue
                    pfile_base="$(basename "$pfile")"
                    pkg_count=0
                    line_no=0
                    while IFS= read -r line || [[ -n "$line" ]]; do
                        line_no=$((line_no + 1))
                        line="${line%$'\r'}"
                        trimmed="$(printf '%s' "$line" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
                        [[ -z "$trimmed" || "$trimmed" == \#* ]] && continue
                        if [[ ! "$trimmed" =~ ^[A-Za-z0-9][A-Za-z0-9+._-]*$ ]]; then
                            printf '  ERRO (%s/%s linha %d): pacote inválido: %s\n' \
                                "$pname" "$pfile_base" "$line_no" "$trimmed"
                            FAILED=1
                            profile_ok=0
                            continue
                        fi
                        pkg_count=$((pkg_count + 1))
                        if [[ "$pfile_base" == "packages.txt" ]] && ! grep -qxF "$trimmed" "$pkgs"; then
                            printf '  ERRO (%s/%s): %s ausente em void_install_pkgs.txt\n' \
                                "$pname" "$pfile_base" "$trimmed"
                            FAILED=1
                            profile_ok=0
                        fi
                    done < "$pfile"
                    if [[ "$pkg_count" -eq 0 ]]; then
                        printf '  ERRO (%s/%s): manifesto de perfil vazio\n' "$pname" "$pfile_base"
                        FAILED=1
                        profile_ok=0
                    fi
                done
                if [[ -f "$pdir/components.txt" ]]; then
                    comp_count=0
                    while IFS= read -r comp_line || [[ -n "$comp_line" ]]; do
                        comp_line="${comp_line%$'\r'}"
                        comp="$(printf '%s' "$comp_line" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e 's/[[:space:]]//g')"
                        [[ -z "$comp" || "$comp" == \#* ]] && continue
                        case "$comp" in
                            pkgs | deploy | system) comp_count=$((comp_count + 1)) ;;
                            *)
                                printf '  ERRO (%s/components.txt): componente inválido: %s\n' "$pname" "$comp"
                                FAILED=1
                                profile_ok=0
                                ;;
                        esac
                    done < "$pdir/components.txt"
                    if [[ "$comp_count" -eq 0 ]]; then
                        printf '  ERRO (%s/components.txt): nenhum componente válido\n' "$pname"
                        FAILED=1
                        profile_ok=0
                    fi
                fi
                if [[ "$profile_ok" -eq 1 ]]; then
                    printf '  ok       perfil %s\n' "$pname"
                fi
            done
        fi
    fi
fi

# Sintaxe: usa o interpretador indicado pelo shebang.
for f in "${SCRIPTS[@]}"; do
    if head -1 "$f" | grep -q "/bin/sh"; then
        interpreter="sh"
    else
        interpreter="bash"
    fi

    if ! "$interpreter" -n "$f"; then
        printf 'ERRO (sintaxe): %s\n' "$f"
        FAILED=1
    fi
done

if [[ "$USE_SHELLCHECK" -eq 1 ]]; then
    if command -v shellcheck > /dev/null 2>&1; then
        for f in "${SCRIPTS[@]}"; do
            if ! shellcheck -x -S warning "$f"; then
                printf 'ERRO (shellcheck): %s\n' "$f"
                FAILED=1
            fi
        done
    else
        printf 'AVISO: shellcheck não encontrado; pulando lint.\n' >&2
    fi
fi

if [[ "$CHECK_SH_FMT" -eq 1 ]]; then
    if command -v shfmt > /dev/null 2>&1; then
        fmt_bad=0
        while IFS= read -r f; do
            [[ -n "$f" ]] || continue
            printf 'ERRO (shfmt): %s\n' "$f"
            fmt_bad=1
        done < <(shfmt -l "${SCRIPTS[@]}")
        if [[ "$fmt_bad" -eq 0 ]]; then
            printf 'shfmt: formatação ok (%d scripts).\n' "${#SCRIPTS[@]}"
        else
            FAILED=1
            printf 'Dica: rode "shfmt -w" nos arquivos acima.\n' >&2
        fi
    else
        printf 'AVISO: shfmt não encontrado; pulando verificação de formatação.\n' >&2
    fi
fi

if [[ "$CHECK_DOCS" -eq 1 ]]; then
    if ! "$REPO_DIR/shortcuts.sh" --check; then
        FAILED=1
    fi
fi

if [[ "$CHECK_CONFIGS" -eq 1 ]]; then
    if ! "$REPO_DIR/validate-configs.sh"; then
        FAILED=1
    fi
fi

if [[ "$FAILED" -eq 0 ]]; then
    printf 'OK: scripts válidos.\n'
fi
exit "$FAILED"
