#!/usr/bin/env bash
# =============================================================================
# deploy.sh -- copia as configurações do repositório para $HOME/.config e $HOME
# =============================================================================
#
# Uso:
#   ./deploy.sh              Copia repo -> ~/.config (backup do que for substituído)
#   ./deploy.sh --pull       Copia ~/.config -> repo (para commitar mudanças locais)
#   ./deploy.sh --generate   Depois de copiar, regenera as cores do tema atual
#   ./deploy.sh --prune      Remove em ~/.config arquivos que saíram do repo
#   ./deploy.sh --dry-run    Mostra o que seria feito, sem alterar nada
#   ./deploy.sh --rollback ID
#                            Restaura um backup por execução (pede confirmação;
#                            use --yes para confirmar ou --dry-run para prévia)
#   ./deploy.sh --yes        Confirma --rollback sem prompt (não interativo)
#   ./deploy.sh --help       Ajuda
#
# Não usa symlinks: os arquivos são copiados. Backups dos arquivos substituídos
# ficam em ~/.cache/void-niri/backups/<timestamp>-<pid>/ (push e --pull), com
# manifesto das alterações para permitir rollback integral (restaura arquivos
# sobrescritos/removidos e apaga arquivos/diretórios criados pela execução).
#
# Arquivos de tema gerados (cores do wallpaper) nunca são copiados do repo nem
# voltam no --pull; quando faltam em ~/.config são semeados a partir de
# defaults/, e --generate os regenera com a paleta atual.
#
# --pull copia apenas os diretórios/arquivos gerenciados, exceto wallpapers
# pessoais: de ~/.config/wallpapers só o default-dark.png é versionado.
# =============================================================================

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/void-niri"
TARGETS=(
    niri scripts rofi swayidle wallpapers
    cava fastfetch kitty mako mpv swaylock waybar zathura
    xdg-desktop-portal-wlr autostart gtk-3.0 gtk-4.0 qt6ct nwg-look
)

# Arquivos soltos do $HOME versionados junto (fora de ~/.config).
HOME_FILES=(.bashrc)

# Arquivos soltos em ~/.config versionados (além dos diretórios em TARGETS).
CONFIG_FILES=(mimeapps.list user-dirs.dirs user-dirs.locale)

# Arquivos de tema gerados a partir do wallpaper (run-scripts.sh).
# A fonte versionada fica em defaults/<app>/<arquivo>. O deploy nunca os copia
# do repo nem os traz de volta no --pull; se faltarem em ~/.config, são
# semeados a partir de defaults/ para o ambiente funcionar sem paleta.
GENERATED=(
    rofi/colors.rasi
    waybar/colors-waybar.css
    kitty/colors-kitty.conf
    swaylock/config
    mako/config
    zathura/zathurarc
    cava/themes/colors
)

DEFAULTS_DIR="$REPO_DIR/defaults"

MODE="push"
DRY_RUN=0
GENERATE=0
PRUNE=0
ROLLBACK_ID=""
ASSUME_YES=0
BACKUPS_DIR="$CACHE_DIR/backups"
BACKUP_ROOT="$BACKUPS_DIR/$(date +%Y%m%d-%H%M%S)-$$"
MANIFEST="$BACKUP_ROOT/manifest.tsv"
TMP_DIR="$(mktemp -d)" || {
    printf '[deploy.sh] ERRO: não foi possível criar diretório temporário\n' >&2
    exit 1
}
cleanup() { rm -rf -- "$TMP_DIR"; }
trap cleanup EXIT

usage() {
    sed -n '2,27p' "${BASH_SOURCE[0]}" | sed 's/^#//'
    exit 0
}

log() { printf '[deploy.sh] %s\n' "$*"; }
warn() { printf '[deploy.sh] AVISO: %s\n' "$*" >&2; }
err() {
    printf '[deploy.sh] ERRO: %s\n' "$*" >&2
    exit 1
}

# Monta os --exclude do rsync para os arquivos gerados de um alvo.
generated_excludes() {
    local name="$1" rel
    for rel in "${GENERATED[@]}"; do
        if [[ "$rel" == "$name/"* ]]; then
            printf '%s\0' "--exclude=/${rel#"$name/"}"
        fi
    done
}

# Devolve em stdout os argumentos de exclusão já separados em linhas NUL.
collect_generated_excludes() {
    local name="$1" arg
    while IFS= read -r -d '' arg; do
        GEN_ARGS+=("$arg")
    done < <(generated_excludes "$name")
}

while (($#)); do
    case "$1" in
        --pull) MODE="pull" ;;
        --generate) GENERATE=1 ;;
        --prune) PRUNE=1 ;;
        --dry-run) DRY_RUN=1 ;;
        --yes | -y) ASSUME_YES=1 ;;
        --rollback)
            [[ $# -ge 2 ]] || err "--rollback requer um ID de backup (veja ~/.cache/void-niri/backups/)"
            ROLLBACK_ID="$2"
            shift
            ;;
        --help | -h) usage ;;
        *) err "Opção desconhecida: $1 (use --help)" ;;
    esac
    shift
done

[[ "$MODE" == "pull" && "$GENERATE" -eq 1 ]] && err "--pull e --generate não podem ser usados juntos"
[[ "$MODE" == "pull" && "$PRUNE" -eq 1 ]] && err "--pull e --prune não podem ser usados juntos"
if [[ -n "$ROLLBACK_ID" ]]; then
    [[ "$MODE" == "push" && "$GENERATE" -eq 0 && "$PRUNE" -eq 0 ]] ||
        err "--rollback não pode ser combinado com --pull/--generate/--prune"
else
    command -v rsync > /dev/null 2>&1 || err "rsync não encontrado (instale com: sudo xbps-install -S rsync)"
fi

# Backups são criados sob demanda (rsync --backup-dir / mkdir no ramo de cópia),
# para que um deploy sem alterações não crie diretórios vazios.
prepare_backup_dir() {
    return 0
}

ensure_backup_root() {
    [[ -d "$BACKUP_ROOT" ]] || mkdir -p -- "$BACKUP_ROOT"
}

# Registra no manifesto um arquivo/diretório criado pela execução (removido no
# rollback). Escopos: live-config, live-home, repo-config, repo-home.
record_created() {
    local kind="$1" scope="$2" path="$3"
    [[ "$DRY_RUN" -eq 1 ]] && return 0
    ensure_backup_root
    printf '%s\t%s\t%s\n' "$kind" "$scope" "$path" >> "$MANIFEST"
}

snapshot_files() {
    local dir="$1" out="$2"
    if [[ -d "$dir" && ! -L "$dir" ]]; then
        find "$dir" -mindepth 1 \( -type f -o -type l \) -printf '%P\n' 2> /dev/null |
            LC_ALL=C sort > "$out"
    else
        : > "$out"
    fi
}

snapshot_dirs() {
    local dir="$1" out="$2"
    if [[ -d "$dir" && ! -L "$dir" ]]; then
        find "$dir" -mindepth 1 -type d -printf '%P\n' 2> /dev/null |
            LC_ALL=C sort > "$out"
    else
        : > "$out"
    fi
}

# Compara snapshots antes/depois e registra arquivos/diretórios criados.
record_tree_created() {
    local scope="$1" target_path="$2" before_files="$3" after_files="$4"
    local before_dirs="$5" after_dirs="$6" existed="$7" rel
    if [[ "$existed" -eq 0 ]]; then
        record_created created-dir "$scope" "$target_path"
    fi
    while IFS= read -r rel; do
        [[ -n "$rel" ]] || continue
        record_created created-dir "$scope" "$target_path/$rel"
    done < <(LC_ALL=C comm -13 "$before_dirs" "$after_dirs")
    while IFS= read -r rel; do
        [[ -n "$rel" ]] || continue
        record_created created "$scope" "$target_path/$rel"
    done < <(LC_ALL=C comm -13 "$before_files" "$after_files")
}

push_target() {
    local name="$1"
    local src="$REPO_DIR/.config/$name"
    local dst="$CONFIG_DIR/$name"
    local -a GEN_ARGS=()

    [[ -d "$src" ]] || {
        warn "Origem não encontrada, ignorando: $src"
        return
    }
    collect_generated_excludes "$name"

    local existed=0
    [[ -d "$dst" && ! -L "$dst" ]] && existed=1
    if [[ "$DRY_RUN" -eq 0 ]]; then
        snapshot_files "$dst" "$TMP_DIR/before-files"
        snapshot_dirs "$dst" "$TMP_DIR/before-dirs"
    fi

    # Remove symlink antigo para nunca escrever dentro do repo.
    if [[ -L "$dst" ]]; then
        if [[ "$DRY_RUN" -eq 1 ]]; then
            log "Removeria o symlink: $dst"
        else
            prepare_backup_dir
            mkdir -p "$BACKUP_ROOT/$name"
            mv "$dst" "$BACKUP_ROOT/$name/$(basename "$dst").symlink"
            log "Symlink removido: $dst (guardado em $BACKUP_ROOT/$name/)"
        fi
    fi

    if [[ -e "$dst" && ! -d "$dst" ]]; then
        err "$dst existe e não é um diretório"
    fi

    local args=(-a "${GEN_ARGS[@]}" --backup --backup-dir="$BACKUP_ROOT/$name" --itemize-changes
        --exclude='__pycache__/' --exclude='*.pyc')
    [[ "$DRY_RUN" -eq 1 ]] && args+=(-n)
    # wallpapers nunca são podados: a pasta pode conter imagens pessoais.
    [[ "$PRUNE" -eq 1 && "$name" != "wallpapers" ]] && args+=(--delete)

    if [[ "$DRY_RUN" -eq 0 ]]; then
        prepare_backup_dir
        mkdir -p "$dst"
    fi

    log "Copiando $src -> $dst"
    rsync "${args[@]}" "$src/" "$dst/"

    if [[ "$DRY_RUN" -eq 0 ]]; then
        snapshot_files "$dst" "$TMP_DIR/after-files"
        snapshot_dirs "$dst" "$TMP_DIR/after-dirs"
        record_tree_created live-config "$name" \
            "$TMP_DIR/before-files" "$TMP_DIR/after-files" \
            "$TMP_DIR/before-dirs" "$TMP_DIR/after-dirs" "$existed"
    fi
}

pull_target() {
    local name="$1"
    local src="$CONFIG_DIR/$name"
    local dst="$REPO_DIR/.config/$name"
    local -a GEN_ARGS=()

    [[ -d "$src" ]] || {
        warn "Origem não encontrada, ignorando: $src"
        return
    }
    collect_generated_excludes "$name"

    # Só o wallpaper padrão é versionado; os demais são pessoais.
    if [[ "$name" == "wallpapers" ]]; then
        if [[ -f "$src/default-dark.png" ]]; then
            if [[ "$DRY_RUN" -eq 0 && -f "$dst/default-dark.png" ]] &&
                cmp -s -- "$src/default-dark.png" "$dst/default-dark.png"; then
                return 0
            fi
            if [[ "$DRY_RUN" -eq 1 ]]; then
                log "Copiaria $src/default-dark.png -> $dst/default-dark.png"
            else
                existed_wall=0
                [[ -f "$dst/default-dark.png" ]] && existed_wall=1
                prepare_backup_dir
                mkdir -p "$BACKUP_ROOT/repo/$name"
                [[ -f "$dst/default-dark.png" ]] && cp -p "$dst/default-dark.png" "$BACKUP_ROOT/repo/$name/default-dark.png"
                mkdir -p "$dst"
                cp -p "$src/default-dark.png" "$dst/default-dark.png"
                if [[ "$existed_wall" -eq 0 ]]; then
                    record_created created repo-config "$name/default-dark.png"
                fi
                log "Copiado: default-dark.png"
            fi
        else
            warn "Wallpaper padrão não encontrado: $src/default-dark.png"
        fi
        return
    fi

    local existed=0
    [[ -d "$dst" && ! -L "$dst" ]] && existed=1
    if [[ "$DRY_RUN" -eq 0 ]]; then
        snapshot_files "$dst" "$TMP_DIR/before-files"
        snapshot_dirs "$dst" "$TMP_DIR/before-dirs"
    fi

    local args=(-a "${GEN_ARGS[@]}" --backup --backup-dir="$BACKUP_ROOT/repo/$name" --itemize-changes
        --exclude='*.bak-*' --exclude='*~' --exclude='*.tmp'
        --exclude='__pycache__/' --exclude='*.pyc')
    [[ "$DRY_RUN" -eq 1 ]] && args+=(-n)
    if [[ "$DRY_RUN" -eq 0 ]]; then
        prepare_backup_dir
        mkdir -p "$dst"
    fi

    log "Copiando $src -> $dst"
    rsync "${args[@]}" "$src/" "$dst/"

    if [[ "$DRY_RUN" -eq 0 ]]; then
        snapshot_files "$dst" "$TMP_DIR/after-files"
        snapshot_dirs "$dst" "$TMP_DIR/after-dirs"
        record_tree_created repo-config "$name" \
            "$TMP_DIR/before-files" "$TMP_DIR/after-files" \
            "$TMP_DIR/before-dirs" "$TMP_DIR/after-dirs" "$existed"
    fi
}

generate_theme() {
    local runner="$CONFIG_DIR/scripts/run-scripts.sh"

    if [[ ! -x "$runner" ]]; then
        warn "run-scripts.sh não encontrado em $runner; pulando geração de cores"
        return
    fi
    if [[ "$DRY_RUN" -eq 1 ]]; then
        log "Rodaria $runner (gera as cores do wallpaper atual)"
        return
    fi

    log "Gerando cores do tema atual com run-scripts.sh"
    if ! "$runner"; then
        warn "run-scripts.sh falhou (há wallpaper e ferramenta de paleta configurados?)"
        warn "Rode manualmente: $runner [imagem]"
    fi
}

# Semeia os arquivos gerados que faltarem, a partir de defaults/. Assim um
# clone novo tem tema funcional mesmo antes da primeira geração de paleta.
seed_generated() {
    local rel src dst
    for rel in "${GENERATED[@]}"; do
        src="$DEFAULTS_DIR/$rel"
        dst="$CONFIG_DIR/$rel"
        [[ -f "$src" ]] || {
            warn "Default ausente: $src"
            continue
        }
        [[ -e "$dst" ]] && continue

        if [[ "$DRY_RUN" -eq 1 ]]; then
            log "Semearia default: $rel"
        else
            if [[ ! -d "$(dirname "$dst")" ]]; then
                record_created created-dir live-config "$(dirname "$rel")"
            fi
            mkdir -p "$(dirname "$dst")"
            record_created created live-config "$rel"
            cp -p "$src" "$dst"
            log "Default semeado: $rel"
        fi
    done
}

pull_home_file() {
    local name="$1"
    local src="$HOME/$name"
    local dst="$REPO_DIR/$name"

    [[ -f "$src" ]] || {
        warn "Arquivo não encontrado, ignorando: $src"
        return
    }

    if [[ "$DRY_RUN" -eq 0 && -f "$dst" ]] && cmp -s -- "$src" "$dst"; then
        return 0
    fi

    if [[ "$DRY_RUN" -eq 1 ]]; then
        log "Copiaria $src -> $dst"
    else
        local existed=1
        [[ -f "$dst" ]] || existed=0
        prepare_backup_dir
        mkdir -p "$BACKUP_ROOT/repo/home"
        [[ -f "$dst" ]] && cp -p "$dst" "$BACKUP_ROOT/repo/home/$name"
        cp -p "$src" "$dst"
        if [[ "$existed" -eq 0 ]]; then
            record_created created repo-home "$name"
        fi
        log "Copiado: $name"
    fi
}

pull_config_file() {
    local name="$1"
    local src="$CONFIG_DIR/$name"
    local dst="$REPO_DIR/.config/$name"

    [[ -f "$src" ]] || {
        warn "Arquivo não encontrado, ignorando: $src"
        return
    }

    if [[ "$DRY_RUN" -eq 0 && -f "$dst" ]] && cmp -s -- "$src" "$dst"; then
        return 0
    fi

    if [[ "$DRY_RUN" -eq 1 ]]; then
        log "Copiaria $src -> $dst"
    else
        local existed=1
        [[ -f "$dst" ]] || existed=0
        prepare_backup_dir
        mkdir -p "$BACKUP_ROOT/repo/config"
        [[ -f "$dst" ]] && cp -p "$dst" "$BACKUP_ROOT/repo/config/$(basename "$name")"
        mkdir -p "$(dirname "$dst")"
        cp -p "$src" "$dst"
        if [[ "$existed" -eq 0 ]]; then
            record_created created repo-config "$name"
        fi
        log "Copiado: $name"
    fi
}

push_config_file() {
    local name="$1"
    local src="$REPO_DIR/.config/$name"
    local dst="$CONFIG_DIR/$name"

    [[ -f "$src" ]] || {
        warn "Arquivo não encontrado, ignorando: $src"
        return
    }

    # Remove symlink antigo para não seguir link e sobrescrever alvo fora do esperado.
    local had_regular=0
    [[ -f "$dst" && ! -L "$dst" ]] && had_regular=1
    if [[ -L "$dst" ]]; then
        if [[ "$DRY_RUN" -eq 1 ]]; then
            log "Removeria o symlink: $dst"
            return
        fi
        prepare_backup_dir
        mkdir -p "$BACKUP_ROOT/config"
        mv "$dst" "$BACKUP_ROOT/config/$(basename "$name").symlink"
        log "Symlink removido: $dst (guardado em $BACKUP_ROOT/config/)"
    fi

    if [[ "$DRY_RUN" -eq 0 && -f "$dst" ]] && cmp -s -- "$src" "$dst"; then
        return 0
    fi

    if [[ "$DRY_RUN" -eq 1 ]]; then
        log "Copiaria $src -> $dst"
        return
    fi
    prepare_backup_dir
    mkdir -p "$BACKUP_ROOT/config"
    [[ -f "$dst" ]] && cp -p "$dst" "$BACKUP_ROOT/config/$(basename "$name")"
    mkdir -p "$(dirname "$dst")"
    cp -p "$src" "$dst"
    if [[ "$had_regular" -eq 0 ]]; then
        record_created created live-config "$name"
    fi
    log "Copiado: $name"
}

push_home_file() {
    local name="$1"
    local src="$REPO_DIR/$name"
    local dst="$HOME/$name"

    [[ -f "$src" ]] || {
        warn "Arquivo não encontrado, ignorando: $src"
        return
    }

    # Remove symlink antigo para não seguir link e sobrescrever alvo fora do esperado.
    local had_regular=0
    [[ -f "$dst" && ! -L "$dst" ]] && had_regular=1
    if [[ -L "$dst" ]]; then
        if [[ "$DRY_RUN" -eq 1 ]]; then
            log "Removeria o symlink: $dst"
            return
        fi
        prepare_backup_dir
        mkdir -p "$BACKUP_ROOT/home"
        mv "$dst" "$BACKUP_ROOT/home/${name}.symlink"
        log "Symlink removido: $dst (guardado em $BACKUP_ROOT/home/)"
    fi

    if [[ "$DRY_RUN" -eq 0 && -f "$dst" ]] && cmp -s -- "$src" "$dst"; then
        return 0
    fi

    if [[ "$DRY_RUN" -eq 1 ]]; then
        log "Copiaria $src -> $dst"
        return
    fi
    prepare_backup_dir
    mkdir -p "$BACKUP_ROOT/home"
    [[ -f "$dst" ]] && cp -p "$dst" "$BACKUP_ROOT/home/$name"
    cp -p "$src" "$dst"
    if [[ "$had_regular" -eq 0 ]]; then
        record_created created live-home "$name"
    fi
    log "Copiado: $name"
}

is_backup_target() {
    local top="$1" t
    for t in "${TARGETS[@]}"; do
        [[ "$top" == "$t" ]] && return 0
    done
    return 1
}

rollback_backup() {
    local id="$1"
    case "$id" in
        '' | .* | */* | *..*) err "ID de backup inválido: $id" ;;
    esac
    local dir="$BACKUPS_DIR/$id"
    [[ -d "$dir" ]] || err "backup não encontrado: $id (veja $BACKUPS_DIR)"

    local -a remove_files=() remove_dirs=()
    local -a restore_src=() restore_dst=()
    local kind scope path base
    if [[ -f "$dir/manifest.tsv" ]]; then
        while IFS=$'\t' read -r kind scope path; do
            [[ -n "${kind:-}" ]] || continue
            case "$kind" in \#*) continue ;; esac
            case "$scope" in
                live-config) base="$CONFIG_DIR" ;;
                live-home) base="$HOME" ;;
                repo-config) base="$REPO_DIR/.config" ;;
                repo-home) base="$REPO_DIR" ;;
                *) err "manifesto inválido no backup $id: escopo '$scope'" ;;
            esac
            if [[ -z "${path:-}" || "$path" == /* || "/$path/" == *"/../"* ]]; then
                err "manifesto inválido no backup $id: caminho '$path'"
            fi
            case "$kind" in
                created) remove_files+=("$base/$path") ;;
                created-dir) remove_dirs+=("$base/$path") ;;
                *) err "manifesto inválido no backup $id: tipo '$kind'" ;;
            esac
        done < "$dir/manifest.tsv"
    fi

    local src rel dest top
    while IFS= read -r -d '' src; do
        rel="${src#"$dir"/}"
        [[ "$rel" == "manifest.tsv" ]] && continue
        case "$rel" in
            repo/home/*) dest="$REPO_DIR/${rel#repo/home/}" ;;
            repo/config/*) dest="$REPO_DIR/.config/${rel#repo/config/}" ;;
            repo/*)
                top="${rel#repo/}"
                top="${top%%/*}"
                is_backup_target "$top" || err "backup com alvo desconhecido: $rel"
                dest="$REPO_DIR/.config/${rel#repo/}"
                ;;
            home/*) dest="$HOME/${rel#home/}" ;;
            config/*) dest="$CONFIG_DIR/${rel#config/}" ;;
            */*)
                top="${rel%%/*}"
                is_backup_target "$top" || err "backup com alvo desconhecido: $rel"
                dest="$CONFIG_DIR/$rel"
                ;;
            *) err "caminho inesperado no backup $id: $rel" ;;
        esac
        if [[ "$dest" == *.symlink ]]; then
            dest="${dest%.symlink}"
        fi
        restore_src+=("$src")
        restore_dst+=("$dest")
    done < <(find "$dir" -mindepth 1 \( -type f -o -type l \) -print0 | LC_ALL=C sort -z)

    if [[ ! -f "$dir/manifest.tsv" && ${#restore_src[@]} -eq 0 ]]; then
        err "backup vazio ou inválido: $id"
    fi

    local total=$((${#remove_files[@]} + ${#remove_dirs[@]} + ${#restore_src[@]}))
    if [[ "$total" -eq 0 ]]; then
        log "Backup $id sem alterações para restaurar."
        return 0
    fi

    local p
    log "Backup: $dir"
    for p in ${remove_files[@]+"${remove_files[@]}"}; do
        log "[rollback] removeria arquivo: $p"
    done
    for p in ${remove_dirs[@]+"${remove_dirs[@]}"}; do
        log "[rollback] removeria diretório (se vazio): $p"
    done
    local i
    for ((i = 0; i < ${#restore_src[@]}; i++)); do
        log "[rollback] restauraria: ${restore_src[$i]} -> ${restore_dst[$i]}"
    done

    if [[ "$DRY_RUN" -eq 1 ]]; then
        log "[dry-run] nenhuma alteração feita"
        return 0
    fi

    if [[ "$ASSUME_YES" -ne 1 ]]; then
        if [[ -t 0 ]]; then
            local answer=""
            printf '[deploy.sh] Confirmar restauração do backup %s? [s/N] ' "$id" >&2
            read -r answer || answer=""
            case "$answer" in
                [sS]*) ;;
                *) err "restauração cancelada" ;;
            esac
        else
            err "confirme a restauração com --yes (ou use --dry-run para apenas ver o plano)"
        fi
    fi

    for p in ${remove_files[@]+"${remove_files[@]}"}; do
        if [[ -e "$p" || -L "$p" ]]; then
            rm -f -- "$p"
            log "removido (criado no deploy): $p"
        fi
    done

    local sorted_dirs="$TMP_DIR/rollback-dirs"
    if [[ ${#remove_dirs[@]} -gt 0 ]]; then
        printf '%s\n' "${remove_dirs[@]}" | LC_ALL=C sort -r > "$sorted_dirs"
    else
        : > "$sorted_dirs"
    fi
    while IFS= read -r p; do
        [[ -n "$p" ]] || continue
        if rmdir --ignore-fail-on-non-empty -- "$p" 2> /dev/null; then
            log "removido (diretório criado): $p"
        fi
    done < "$sorted_dirs"

    for ((i = 0; i < ${#restore_src[@]}; i++)); do
        src="${restore_src[$i]}"
        dest="${restore_dst[$i]}"
        case "$dest" in
            '' | /) err "destino inválido no rollback: '$dest'" ;;
        esac
        mkdir -p -- "$(dirname -- "$dest")"
        rm -rf -- "$dest"
        cp -a -- "$src" "$dest"
        log "restaurado: $dest"
    done

    log "Rollback concluído (backup: $dir)"
}

if [[ -n "$ROLLBACK_ID" ]]; then
    rollback_backup "$ROLLBACK_ID"
    exit 0
fi

for target in "${TARGETS[@]}"; do
    if [[ "$MODE" == "pull" ]]; then
        pull_target "$target"
    else
        push_target "$target"
    fi
done

for name in "${CONFIG_FILES[@]}"; do
    if [[ "$MODE" == "pull" ]]; then
        pull_config_file "$name"
    else
        push_config_file "$name"
    fi
done

for name in "${HOME_FILES[@]}"; do
    if [[ "$MODE" == "pull" ]]; then
        pull_home_file "$name"
    else
        push_home_file "$name"
    fi
done

if [[ "$MODE" == "push" ]]; then
    seed_generated
    [[ "$GENERATE" -eq 1 ]] && generate_theme
fi

if [[ "$DRY_RUN" -eq 0 && -d "$BACKUP_ROOT" ]]; then
    log "Backups desta execução: $BACKUP_ROOT"
fi
if [[ "$MODE" == "pull" ]]; then
    log "Pronto. Revise as mudanças com: git -C \"$REPO_DIR\" diff"
fi
