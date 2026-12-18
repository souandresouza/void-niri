#!/usr/bin/env bash
# Testes de shortcuts.sh (README gerado a partir do config.kdl).
# Uso: bash tests/test_shortcuts.sh

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0
FAIL=0

ok() {
    PASS=$((PASS + 1))
    printf '[PASS] %s\n' "$1"
}
bad() {
    FAIL=$((FAIL + 1))
    printf '[FAIL] %s\n' "$1" >&2
}

assert_contains() {
    if grep -qF -- "$3" "$2"; then ok "$1"; else bad "$1 (missing: $3)"; fi
}

assert_not_contains() {
    if grep -qF -- "$3" "$2"; then bad "$1 (found: $3)"; else ok "$1"; fi
}

TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

CONFIG="$TMP/config.kdl"
README="$TMP/README.md"

write_fixture() {
    cat > "$CONFIG" << 'EOF'
// config de teste
binds {
    // --- Geral ---
    Mod+Shift+Slash { show-hotkey-overlay; }

    // --- Apps ---
    Super+Space hotkey-overlay-title="Launcher: rofi" { spawn "rofi" "-show" "drun"; }
    Super+Return { spawn "kitty"; }
}
EOF
    cat > "$README" << 'EOF'
# Teste

<!-- shortcuts:start -->
conteudo antigo
<!-- shortcuts:end -->

rodape
EOF
}

run_shortcuts() {
    VOID_NIRI_CONFIG="$CONFIG" VOID_NIRI_README="$README" \
        bash "$ROOT/shortcuts.sh" "$@"
}

# 1) --help e opção inválida.
if run_shortcuts --help > "$TMP/help.txt" 2>&1; then ok "--help"; else bad "--help"; fi
assert_contains "--help cita --write" "$TMP/help.txt" "--write"
if run_shortcuts --opcao-invalida > /dev/null 2>&1; then
    bad "opção inválida falha"
else
    ok "opção inválida falha"
fi

# 2) README desatualizado -> --check falha; --print não altera o README.
write_fixture
before="$(cat "$README")"
if run_shortcuts --check > "$TMP/check-old.txt" 2>&1; then
    bad "--check detecta README desatualizado"
else
    ok "--check detecta README desatualizado"
fi
assert_contains "--check sugere --write" "$TMP/check-old.txt" "Rode: ./shortcuts.sh --write"

if run_shortcuts --print > "$TMP/print.txt" 2>&1; then ok "--print"; else bad "--print"; fi
assert_contains "--print gera atalho geral" "$TMP/print.txt" '`Mod+Shift+Slash`'
assert_contains "--print gera override de título" "$TMP/print.txt" "**Launcher: rofi**"
assert_contains "--print gera grupo" "$TMP/print.txt" "### Apps"
if [[ "$(cat "$README")" == "$before" ]]; then
    ok "--print não altera README"
else
    bad "--print não altera README"
fi

# 3) --write atualiza somente o bloco entre marcadores e é idempotente.
if run_shortcuts --write > "$TMP/write1.txt" 2>&1; then ok "--write"; else bad "--write"; fi
assert_contains "--write gera linha do atalho" "$README" '| `Super+Return` | `spawn "kitty"` |'
assert_contains "--write gera título do atalho" "$README" '`spawn "rofi" "-show" "drun"`'
assert_not_contains "--write remove conteúdo antigo" "$README" "conteudo antigo"
assert_contains "--write preserva conteúdo anterior" "$README" "# Teste"
assert_contains "--write preserva conteúdo posterior" "$README" "rodape"

if run_shortcuts --check > "$TMP/check-new.txt" 2>&1; then
    ok "--check passa após --write"
else
    bad "--check passa após --write"
    cat "$TMP/check-new.txt" >&2
fi

first="$(cat "$README")"
run_shortcuts --write > /dev/null 2>&1
if [[ "$(cat "$README")" == "$first" ]]; then
    ok "--write é idempotente"
else
    bad "--write é idempotente"
fi

# 4) Config sem binds -> erro; bind fora do padrão de uma linha -> erro.
printf '// sem binds\n' > "$CONFIG"
if run_shortcuts --print > "$TMP/no-binds.txt" 2>&1; then
    bad "config sem binds falha"
else
    ok "config sem binds falha"
fi
assert_contains "erro cita binds ausente" "$TMP/no-binds.txt" "bloco binds não encontrado"

printf 'binds {\n    Super+X {\n        spawn "kitty";\n    }\n}\n' > "$CONFIG"
if run_shortcuts --print > "$TMP/multiline.txt" 2>&1; then
    bad "bind multi-linha falha"
else
    ok "bind multi-linha falha"
fi

# 5) Marcadores ausentes no README -> erro.
write_fixture
printf '# Sem marcadores\n' > "$README"
if run_shortcuts --write > "$TMP/no-markers.txt" 2>&1; then
    bad "README sem marcadores falha"
else
    ok "README sem marcadores falha"
fi
assert_contains "erro cita marcador ausente" "$TMP/no-markers.txt" "marcador ausente"

printf '\n==> %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
