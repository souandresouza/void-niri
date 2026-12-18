#!/bin/sh
# =============================================================================
# install.sh — orquestrador de instalação/ajustes do void-niri
# Uso:
#   sudo sh install.sh [--profile NOME] [--pkgs] [--deploy] [--system] [--all] [--dry-run] [usuario]
#   sudo sh install.sh --help
#   sh install.sh --check-manifest [--profile NOME]  (não requer root)
#   sh install.sh --list-profiles                    (não requer root)
#   sh install.sh --detect-hardware [--profile NOME] (não requer root)
#   sh install.sh --dry-run [--all] [usuario]        (não altera nada)
#
# Padrão (sem flags): aplica ajustes de sistema (setup-root-void.sh).
# --pkgs   instala pacotes de void_install_pkgs.txt (xbps-install; só os ausentes)
# --deploy aplica dotfiles para o usuário (deploy.sh, rodado como o usuário)
# --system aplica ajustes de sistema (greetd/dbus/runit) [padrão]
# --all    pkgs + deploy + system
# --profile NOME usa profiles/NOME (packages.txt/components.txt/extra-packages.txt)
# --dry-run mostra o que seria feito, sem alterar o sistema
# --check-manifest valida o manifesto de pacotes (base ou do perfil) e sai
# --list-profiles lista os perfis disponíveis
# --detect-hardware roda o pré-voo de hardware (GPU/firmware/notebook/saídas) e sai
# =============================================================================

set -eu

die() {
    printf '[void] ERRO: %s\n' "$*" >&2
    exit 1
}
log() { printf '[void] %s\n' "$*"; }

usage() {
    sed -n '2,24p' "$0"
    exit 0
}

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
PKGS_FILE="${VOID_NIRI_PKGS_FILE:-$SCRIPT_DIR/void_install_pkgs.txt}"
PROFILES_DIR="$SCRIPT_DIR/profiles"

DO_PKGS=0
DO_DEPLOY=0
DO_SYSTEM=0
EXPLICIT=0
DRY_RUN=0
CHECK_MANIFEST=0
DETECT_HARDWARE=0
TARGET_USER=""
PROFILE=""

while [ $# -gt 0 ]; do
    case "$1" in
        --pkgs)
            DO_PKGS=1
            EXPLICIT=1
            ;;
        --deploy)
            DO_DEPLOY=1
            EXPLICIT=1
            ;;
        --system)
            DO_SYSTEM=1
            EXPLICIT=1
            ;;
        --all)
            DO_PKGS=1
            DO_DEPLOY=1
            DO_SYSTEM=1
            EXPLICIT=1
            ;;
        --profile)
            [ $# -ge 2 ] || die "--profile requer um nome"
            PROFILE="$2"
            shift
            ;;
        --list-profiles)
            if [ -d "$PROFILES_DIR" ]; then
                for d in "$PROFILES_DIR"/*/; do
                    [ -d "$d" ] || continue
                    basename -- "${d%/}"
                done
            else
                die "diretório de perfis não encontrado: $PROFILES_DIR"
            fi
            exit 0
            ;;
        --dry-run) DRY_RUN=1 ;;
        --check-manifest) CHECK_MANIFEST=1 ;;
        --detect-hardware) DETECT_HARDWARE=1 ;;
        --help | -h) usage ;;
        --*) die "opção desconhecida: $1" ;;
        *)
            [ -z "$TARGET_USER" ] || die "usuário informado mais de uma vez: $1"
            TARGET_USER="$1"
            ;;
    esac
    shift
done

if [ -n "$PROFILE" ]; then
    PROFILE_DIR="$PROFILES_DIR/$PROFILE"
    [ -d "$PROFILE_DIR" ] || die "perfil não encontrado: $PROFILE (use --list-profiles)"
    if [ -f "$PROFILE_DIR/packages.txt" ]; then
        PKGS_FILE="$PROFILE_DIR/packages.txt"
    fi
fi

TMP_DIR=$(mktemp -d) || die "não foi possível criar diretório temporário"
cleanup() { rm -rf -- "$TMP_DIR"; }
trap cleanup EXIT

# Valida o manifesto de pacotes: uma linha por pacote, sem espaços internos;
# linhas em branco e comentários iniciados por # são ignorados.
# Escreve a lista normalizada (um pacote por linha) em $2.
validate_pkgs() {
    manifest="$1"
    output="$2"
    [ -f "$manifest" ] || die "lista de pacotes não encontrada: $manifest"
    awk '
        { sub(/\r$/, "") }
        {
            line = $0
            sub(/^[ \t]+/, "", line)
            sub(/[ \t]+$/, "", line)
            if (line == "" || line ~ /^#/) next
            if (line !~ /^[A-Za-z0-9][A-Za-z0-9+._-]*$/) {
                printf "[void] ERRO: linha %d inválida no manifesto: %s\n", NR, $0 > "/dev/stderr"
                bad = 1
                next
            }
            print line
            count++
        }
        END {
            if (bad) exit 1
            if (count == 0) {
                print "[void] ERRO: manifesto de pacotes vazio" > "/dev/stderr"
                exit 1
            }
        }
    ' "$manifest" > "$output" || return 1
}

# Monta a lista efetiva de pacotes (manifesto base/perfil + extra do perfil),
# normalizada e sem duplicatas, em $TMP_DIR/valid.txt.
build_pkgs_list() {
    validate_pkgs "$PKGS_FILE" "$TMP_DIR/valid.txt" || die "manifesto inválido: $PKGS_FILE"
    if [ -n "$PROFILE" ] && [ -f "$PROFILES_DIR/$PROFILE/extra-packages.txt" ]; then
        extra_file="$PROFILES_DIR/$PROFILE/extra-packages.txt"
        validate_pkgs "$extra_file" "$TMP_DIR/extra.txt" || die "manifesto inválido: $extra_file"
        cat "$TMP_DIR/extra.txt" >> "$TMP_DIR/valid.txt"
    fi
    awk '!seen[$0]++' "$TMP_DIR/valid.txt" > "$TMP_DIR/valid.uniq.txt"
    mv -- "$TMP_DIR/valid.uniq.txt" "$TMP_DIR/valid.txt"
}

if [ "$CHECK_MANIFEST" -eq 1 ]; then
    build_pkgs_list
    total=$(wc -l < "$TMP_DIR/valid.txt" | tr -d ' ')
    if [ -n "$PROFILE" ]; then
        log "manifesto válido: $PKGS_FILE [perfil $PROFILE] ($total pacotes)"
    else
        log "manifesto válido: $PKGS_FILE ($total pacotes)"
    fi
    exit 0
fi

run_hardware_preflight() {
    hardware_script="$SCRIPT_DIR/detect-hardware.sh"
    [ -f "$hardware_script" ] || {
        log "pré-voo de hardware indisponível: $hardware_script não encontrado"
        return 0
    }
    build_pkgs_list
    log "pré-voo de hardware (somente leitura; sugestões não instalam nada automaticamente):"
    sh "$hardware_script" --manifest "$TMP_DIR/valid.txt" || log "AVISO: pré-voo de hardware retornou erro"
}

if [ "$DETECT_HARDWARE" -eq 1 ]; then
    build_pkgs_list
    if [ ! -f "$SCRIPT_DIR/detect-hardware.sh" ]; then
        die "detect-hardware.sh não encontrado em $SCRIPT_DIR"
    fi
    sh "$SCRIPT_DIR/detect-hardware.sh" --manifest "$TMP_DIR/valid.txt"
    exit 0
fi

if [ "$DRY_RUN" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then
    die "rode como root: sudo sh $0 [--all] [usuario]"
fi

# Componentes padrão do perfil (quando nenhuma flag de componente foi passada).
if [ -n "$PROFILE" ] && [ "$EXPLICIT" -eq 0 ] && [ -f "$PROFILES_DIR/$PROFILE/components.txt" ]; then
    comp_count=0
    while IFS= read -r comp_raw; do
        comp=$(printf '%s' "$comp_raw" | tr -d ' \t\r')
        case "$comp" in
            '' | \#*) continue ;;
        esac
        case "$comp" in
            pkgs) DO_PKGS=1 ;;
            deploy) DO_DEPLOY=1 ;;
            system) DO_SYSTEM=1 ;;
            *) die "componente inválido no perfil $PROFILE: $comp" ;;
        esac
        comp_count=$((comp_count + 1))
    done < "$PROFILES_DIR/$PROFILE/components.txt"
    [ "$comp_count" -gt 0 ] || die "perfil $PROFILE sem componentes válidos"
    EXPLICIT=1
fi

if [ "$EXPLICIT" -eq 0 ]; then
    DO_SYSTEM=1
fi

if [ -z "$TARGET_USER" ]; then
    TARGET_USER="${SUDO_USER:-}"
fi
if [ -z "$TARGET_USER" ] || [ "$TARGET_USER" = "root" ]; then
    TARGET_USER=$(awk -F: '$3>=1000 && $3<65534 && $7 !~ /nologin|false/ {print $1; exit}' /etc/passwd || true)
fi
[ -n "$TARGET_USER" ] || die "usuario nao detectado; passe: sudo sh $0 [opcoes] seuuser"
id "$TARGET_USER" > /dev/null 2>&1 || die "usuario '$TARGET_USER' nao existe"

USER_HOME=$(getent passwd "$TARGET_USER" | cut -d: -f6)
[ -n "$USER_HOME" ] || die "home de '$TARGET_USER' nao encontrado"

log "usuario alvo: $TARGET_USER ($USER_HOME)"
if [ "$DRY_RUN" -eq 1 ]; then
    log "[dry-run] nenhuma alteração será feita"
fi

# [pré-voo] diagnóstico de GPU/firmware/notebook/saídas; nunca instala pacotes.
run_hardware_preflight

# [root] operações privilegiadas: pacotes e ajustes de sistema.
if [ "$DO_PKGS" -eq 1 ]; then
    command -v xbps-install > /dev/null 2>&1 || [ "$DRY_RUN" -eq 1 ] ||
        die "xbps-install não encontrado (este passo requer Void Linux)"
    build_pkgs_list

    # Lista de pacotes instalados (nome sem versão), quando xbps-query existir.
    if command -v xbps-query > /dev/null 2>&1; then
        xbps-query -l 2> /dev/null |
            awk '$1 == "ii" { p = $2; sub(/-[^-]+$/, "", p); print p }' |
            sort -u > "$TMP_DIR/installed.txt"
    else
        : > "$TMP_DIR/installed.txt"
    fi
    awk 'FILENAME == ARGV[1] { inst[$0] = 1; next } !($0 in inst)' \
        "$TMP_DIR/installed.txt" "$TMP_DIR/valid.txt" > "$TMP_DIR/missing.txt"

    total=$(wc -l < "$TMP_DIR/valid.txt" | tr -d ' ')
    missing=$(wc -l < "$TMP_DIR/missing.txt" | tr -d ' ')
    if [ "$missing" -eq 0 ]; then
        log "todos os $total pacotes já estão instalados; nada a fazer"
    elif [ "$DRY_RUN" -eq 1 ]; then
        log "[dry-run] instalaria $missing de $total pacotes ausentes:"
        sed 's/^/  - /' "$TMP_DIR/missing.txt"
    else
        log "instalando $missing de $total pacotes ausentes de $PKGS_FILE"
        # Nomes já validados: apenas [A-Za-z0-9+._-], um por linha.
        xargs xbps-install -Suy -- < "$TMP_DIR/missing.txt" || die "xbps-install falhou"
    fi
fi

# [usuário] cópia de referências e deploy rodam como o usuário alvo, nunca como root.
if [ "$DO_DEPLOY" -eq 1 ]; then
    [ -x "$SCRIPT_DIR/deploy.sh" ] || [ "$DRY_RUN" -eq 1 ] ||
        die "deploy.sh não encontrado/executável em $SCRIPT_DIR"

    for f in void_install_pkgs.txt void_install_guide.md; do
        [ -f "$SCRIPT_DIR/$f" ] || continue
        dst="$USER_HOME/$f"
        if [ "$DRY_RUN" -eq 1 ]; then
            log "[dry-run] copiaria $SCRIPT_DIR/$f -> $dst"
        elif [ -f "$dst" ] && cmp -s -- "$SCRIPT_DIR/$f" "$dst"; then
            :
        elif command -v runuser > /dev/null 2>&1; then
            runuser -u "$TARGET_USER" -- cp -f -- "$SCRIPT_DIR/$f" "$dst"
        else
            su - "$TARGET_USER" -c "cp -f -- '$SCRIPT_DIR/$f' '$dst'"
        fi
    done

    if [ "$DRY_RUN" -eq 1 ]; then
        log "[dry-run] aplicaria dotfiles como $TARGET_USER: bash $SCRIPT_DIR/deploy.sh"
    else
        log "aplicando dotfiles para $TARGET_USER (deploy.sh)"
        if command -v runuser > /dev/null 2>&1; then
            runuser -u "$TARGET_USER" -- env \
                HOME="$USER_HOME" \
                XDG_CONFIG_HOME="$USER_HOME/.config" \
                XDG_CACHE_HOME="$USER_HOME/.cache" \
                bash "$SCRIPT_DIR/deploy.sh"
        else
            su - "$TARGET_USER" -c "bash '$SCRIPT_DIR/deploy.sh'"
        fi
    fi
fi

# [root] ajustes de sistema (transacional em setup-root-void.sh).
if [ "$DO_SYSTEM" -eq 1 ]; then
    if [ "$DRY_RUN" -eq 1 ]; then
        log "[dry-run] aplicaria ajustes de sistema: setup-root-void.sh $TARGET_USER"
    else
        log "aplicando ajustes de sistema (setup-root-void.sh)"
        bash "$SCRIPT_DIR/setup-root-void.sh" "$TARGET_USER"
    fi
fi

log "concluído."
