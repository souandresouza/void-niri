#!/usr/bin/env bash
# =============================================================================
# shortcuts.sh -- gera/verifica a documentação de atalhos a partir do config.kdl
# =============================================================================
#
# Uso:
#   ./shortcuts.sh --write    Atualiza a seção de atalhos do README.md
#   ./shortcuts.sh --check    Verifica se o README.md está sincronizado
#   ./shortcuts.sh --print    Imprime o Markdown gerado (stdout)
#   ./shortcuts.sh --help     Ajuda
#
# Fonte única de verdade: .config/niri/config.kdl (bloco `binds`).
# Variáveis (para testes):
#   VOID_NIRI_CONFIG=<arquivo>   config alternativo
#   VOID_NIRI_README=<arquivo>   README alternativo
# =============================================================================

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${VOID_NIRI_CONFIG:-$REPO_DIR/.config/niri/config.kdl}"
README="${VOID_NIRI_README:-$REPO_DIR/README.md}"
START_MARK="<!-- shortcuts:start -->"
END_MARK="<!-- shortcuts:end -->"

MODE=""
TMP_DIR="$(mktemp -d)"
cleanup() { rm -rf -- "$TMP_DIR"; }
trap cleanup EXIT

usage() {
    sed -n '2,17p' "${BASH_SOURCE[0]}" | sed 's/^# *//'
    exit 0
}

die() {
    printf '[shortcuts.sh] ERRO: %s\n' "$*" >&2
    exit 1
}

while (($#)); do
    case "$1" in
        --write) MODE="write" ;;
        --check) MODE="check" ;;
        --print) MODE="print" ;;
        --help | -h) usage ;;
        *) die "opção desconhecida: $1 (use --help)" ;;
    esac
    shift
done

[[ -n "$MODE" ]] || die "informe --write, --check ou --print (use --help)"
[[ -f "$CONFIG" ]] || die "config não encontrada: $CONFIG"

# Extrai os binds (chave + ação + hotkey-overlay-title) do bloco `binds` do
# config.kdl e emite Markdown agrupado pelos comentários `// --- grupo ---`.
generate() {
    awk '
        function trim(s) {
            sub(/^[ \t]+/, "", s)
            sub(/[ \t]+$/, "", s)
            return s
        }
        function md(s) {
            gsub(/\|/, "\\|", s)
            return s
        }
        BEGIN {
            inbinds = 0
            found = 0
            rows = 0
            bad = 0
            group = "Geral"
            current = ""
        }
        {
            line = $0
            sub(/\r$/, "", line)
            if (!inbinds) {
                if (line ~ /^[ \t]*binds[ \t]*\{[ \t]*$/) {
                    inbinds = 1
                    found = 1
                }
                next
            }
            if (line ~ /^[ \t]*\}[ \t]*$/) {
                inbinds = 0
                exit
            }
            t = trim(line)
            if (t == "") next
            if (t ~ /^\/\//) {
                comment = trim(substr(t, 3))
                if (comment ~ /^---.*---$/) {
                    group = comment
                    sub(/^-+[ \t]*/, "", group)
                    sub(/[ \t]*-+$/, "", group)
                }
                next
            }
            # Atalho: primeiro token antes de espaço/, {.
            if (!match(t, /^[^ \t{]+/)) {
                printf "[shortcuts.sh] ERRO: linha de bind inválida: %s\n", t > "/dev/stderr"
                bad = 1
                next
            }
            key = substr(t, 1, RLENGTH)
            rest = trim(substr(t, RLENGTH + 1))
            bpos = index(rest, "{")
            epos = 0
            for (i = length(rest); i >= 1; i--) {
                if (substr(rest, i, 1) == "}") {
                    epos = i
                    break
                }
            }
            if (bpos == 0 || epos == 0 || epos <= bpos) {
                printf "[shortcuts.sh] ERRO: bind fora do padrão uma-linha (%s): %s\n", key, t > "/dev/stderr"
                bad = 1
                next
            }
            opts = trim(substr(rest, 1, bpos - 1))
            action = trim(substr(rest, bpos + 1, epos - bpos - 1))
            trailing = trim(substr(rest, epos + 1))
            if (trailing != "" && trailing !~ /^\/\//) {
                printf "[shortcuts.sh] ERRO: texto inesperado após bind (%s): %s\n", key, trailing > "/dev/stderr"
                bad = 1
                next
            }
            sub(/;[ \t]*$/, "", action)
            if (action == "") {
                printf "[shortcuts.sh] ERRO: bind sem ação (%s)\n", key > "/dev/stderr"
                bad = 1
                next
            }
            title = ""
            if (match(opts, /hotkey-overlay-title="[^"]*"/)) {
                title = substr(opts, RSTART, RLENGTH)
                sub(/^hotkey-overlay-title="/, "", title)
                sub(/"$/, "", title)
            }
            if (group != current) {
                if (current != "") print ""
                print "### " group
                print ""
                print "| Atalho | Ação |"
                print "| --- | --- |"
                current = group
            }
            desc = "`" md(action) "`"
            if (title != "") desc = "**" md(title) "** — " desc
            print "| `" md(key) "` | " desc " |"
            rows++
        }
        END {
            if (bad) exit 1
            if (!found) {
                print "[shortcuts.sh] ERRO: bloco binds não encontrado na config" > "/dev/stderr"
                exit 1
            }
            if (rows == 0) {
                print "[shortcuts.sh] ERRO: nenhum atalho encontrado na config" > "/dev/stderr"
                exit 1
            }
        }
    ' "$CONFIG"
}

GEN="$TMP_DIR/shortcuts.md"
{
    printf '_Gerado automaticamente por `./shortcuts.sh` a partir de `.config/niri/config.kdl`. Não edite esta seção manualmente._\n'
    printf '\n`Mod` equivale a `Super` na configuração padrão do Niri. Lista completa de atalhos: `Super+Shift+Slash` (`show-hotkey-overlay`) ou `Super+A`.\n'
    printf '\n'
    generate
} > "$GEN" || die "falha ao gerar atalhos de $CONFIG"

if [[ "$MODE" == "print" ]]; then
    cat "$GEN"
    exit 0
fi

[[ -f "$README" ]] || die "README não encontrado: $README"
grep -qxF -- "$START_MARK" "$README" || die "marcador ausente no README: $START_MARK"
grep -qxF -- "$END_MARK" "$README" || die "marcador ausente no README: $END_MARK"

EXPECTED="$TMP_DIR/README.expected"
awk -v start="$START_MARK" -v end="$END_MARK" -v gen="$GEN" '
    BEGIN {
        n = 0
        while ((getline line < gen) > 0) lines[++n] = line
        close(gen)
        skipping = 0
        seen_start = 0
        seen_end = 0
    }
    $0 == start {
        print
        for (i = 1; i <= n; i++) print lines[i]
        skipping = 1
        seen_start = 1
        next
    }
    $0 == end {
        skipping = 0
        print
        seen_end = 1
        next
    }
    !skipping { print }
    END {
        if (!seen_start || !seen_end) exit 1
    }
' "$README" > "$EXPECTED" || die "marcadores inválidos no README"

if [[ "$MODE" == "check" ]]; then
    if cmp -s -- "$README" "$EXPECTED"; then
        printf '[shortcuts.sh] OK: atalhos do README sincronizados com %s\n' "$CONFIG"
        exit 0
    fi
    printf '[shortcuts.sh] ERRO: README desatualizado em relação a %s\n' "$CONFIG" >&2
    diff -u -- "$README" "$EXPECTED" | sed -n '1,80p' >&2 || true
    printf 'Rode: ./shortcuts.sh --write\n' >&2
    exit 1
fi

cat "$EXPECTED" > "$README"
printf '[shortcuts.sh] README atualizado: %s\n' "$README"
