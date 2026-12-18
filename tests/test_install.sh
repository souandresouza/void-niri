#!/usr/bin/env bash
# Testes de install.sh (validação de manifesto, seletor de pacotes idempotente
# e --dry-run). Testes privilegiados só rodam quando o processo é root.
# Uso: bash tests/test_install.sh

set -uo pipefail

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
    local name="$1" file="$2" want="$3"
    if grep -qF -- "$want" "$file"; then ok "$name"; else bad "$name (missing: $want)"; fi
}

assert_not_contains() {
    local name="$1" file="$2" unwanted="$3"
    if grep -qF -- "$unwanted" "$file"; then bad "$name (found: $unwanted)"; else ok "$name"; fi
}

TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

STUB="$TMP/stub-bin"
mkdir -p "$STUB"

TEST_USER="$(id -un)"
if [[ "$(id -u)" -eq 0 ]]; then
    TEST_USER="nobody"
fi
if ! id "$TEST_USER" > /dev/null 2>&1; then
    bad "usuário de teste ausente: $TEST_USER"
    exit 1
fi

# 1) --help funciona sem root.
if sh "$ROOT/install.sh" --help > "$TMP/help.txt" 2>&1; then
    ok "--help sem root"
else
    bad "--help sem root"
fi

# 2) Manifesto do repo é válido.
if out="$(sh "$ROOT/install.sh" --check-manifest 2>&1)"; then
    if [[ "$out" == *"manifesto válido"* ]]; then ok "manifesto do repo válido"; else bad "mensagem do manifesto válido"; fi
else
    bad "manifesto do repo válido ($out)"
fi

# 3) Manifesto com linha inválida falha apontando a linha.
BAD="$TMP/bad-pkgs.txt"
printf '# comentário\n\nniri\npacote invalido\n-outro\n' > "$BAD"
if VOID_NIRI_PKGS_FILE="$BAD" sh "$ROOT/install.sh" --check-manifest > "$TMP/bad.txt" 2>&1; then
    bad "manifesto inválido rejeitado"
else
    ok "manifesto inválido rejeitado"
fi
assert_contains "erro aponta linha 4" "$TMP/bad.txt" "linha 4"
assert_contains "erro aponta linha 5" "$TMP/bad.txt" "linha 5"

# 4) Manifesto vazio/comentários apenas falha.
EMPTY="$TMP/empty-pkgs.txt"
printf '# nada aqui\n\n' > "$EMPTY"
if VOID_NIRI_PKGS_FILE="$EMPTY" sh "$ROOT/install.sh" --check-manifest > "$TMP/empty.txt" 2>&1; then
    bad "manifesto vazio rejeitado"
else
    ok "manifesto vazio rejeitado"
fi
assert_contains "erro de manifesto vazio" "$TMP/empty.txt" "manifesto de pacotes vazio"

# 4b) Perfis: listagem, validação e manifesto minimal é subconjunto da lista base.
profiles_out="$(sh "$ROOT/install.sh" --list-profiles 2>&1)"
for prof in minimal desktop development; do
    if [[ "$profiles_out" == *"$prof"* ]]; then ok "perfil listado: $prof"; else bad "perfil listado: $prof"; fi
done
if out="$(sh "$ROOT/install.sh" --check-manifest --profile minimal 2>&1)"; then
    if [[ "$out" == *"[perfil minimal]"* ]]; then ok "manifesto do perfil minimal válido"; else bad "mensagem do perfil minimal"; fi
else
    bad "manifesto do perfil minimal válido ($out)"
fi
if out="$(sh "$ROOT/install.sh" --check-manifest --profile development 2>&1)"; then
    if [[ "$out" == *"[perfil development]"* ]]; then ok "manifesto do perfil development válido"; else bad "mensagem do perfil development"; fi
else
    bad "manifesto do perfil development válido ($out)"
fi
if sh "$ROOT/install.sh" --check-manifest --profile inexistente > "$TMP/bad-profile.txt" 2>&1; then
    bad "perfil inexistente rejeitado"
else
    ok "perfil inexistente rejeitado"
fi
assert_contains "erro cita perfil inexistente" "$TMP/bad-profile.txt" "perfil não encontrado"

minimal_bad=""
while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%$'\r'}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    if ! grep -qxF -- "$line" "$ROOT/void_install_pkgs.txt"; then
        minimal_bad="$minimal_bad $line"
    fi
done < "$ROOT/profiles/minimal/packages.txt"
if [[ -z "$minimal_bad" ]]; then
    ok "pacotes do perfil minimal existem em void_install_pkgs.txt"
else
    bad "pacotes do perfil minimal fora da lista base:$minimal_bad"
fi

# 4c) --detect-hardware sem root usa o pré-voo e compara com o manifesto.
assert_contains "--help documenta --detect-hardware" "$TMP/help.txt" "--detect-hardware"
HW="$TMP/hw"
mkdir -p "$HW/sys/bus/pci/devices/0000:01:00.0" "$HW/sys/class/drm" \
    "$HW/sys/class/power_supply" "$HW/sys/class/dmi/id" "$HW/proc"
printf '0x1002\n' > "$HW/sys/bus/pci/devices/0000:01:00.0/vendor"
printf '0x73bf\n' > "$HW/sys/bus/pci/devices/0000:01:00.0/device"
printf '0x030000\n' > "$HW/sys/bus/pci/devices/0000:01:00.0/class"
printf 'vendor_id\t: AuthenticAMD\n' > "$HW/proc/cpuinfo"
printf '3\n' > "$HW/sys/class/dmi/id/chassis_type"
if VOID_NIRI_HW_ROOT="$HW" sh "$ROOT/install.sh" --detect-hardware > "$TMP/detect.txt" 2>&1; then
    ok "install.sh --detect-hardware sem root"
else
    bad "install.sh --detect-hardware sem root"
fi
assert_contains "--detect-hardware mostra GPU" "$TMP/detect.txt" "GPU 1: AMD"
assert_contains "--detect-hardware compara manifesto" "$TMP/detect.txt" "sugestões foram comparadas com o manifesto informado"

# Manifesto de teste com 3 pacotes.
PKGS="$TMP/pkgs.txt"
printf '# pacotes de teste\npkg-a\npkg-b\npkg-c\n' > "$PKGS"
MARKER="$TMP/xbps-install.log"

write_query_stub() {
    cat > "$STUB/xbps-query" << EOF
#!/bin/sh
printf '%b' '$1'
EOF
    chmod +x "$STUB/xbps-query"
}

cat > "$STUB/xbps-install" << EOF
#!/bin/sh
printf '%s\\n' "\$*" >> "$MARKER"
EOF
chmod +x "$STUB/xbps-install"

# 5) --dry-run com todos instalados: nada a fazer e xbps-install não é chamado.
write_query_stub 'ii pkg-a-1.0_1 desc\nii pkg-b-2.0_1 desc\nii pkg-c-3.0_1 desc\n'
rm -f "$MARKER"
if PATH="$STUB:$PATH" VOID_NIRI_PKGS_FILE="$PKGS" \
    sh "$ROOT/install.sh" --dry-run --pkgs "$TEST_USER" > "$TMP/dry-all.txt" 2>&1; then
    ok "dry-run com todos instalados"
else
    bad "dry-run com todos instalados"
fi
assert_contains "dry-run detecta todos instalados" "$TMP/dry-all.txt" "todos os 3 pacotes já estão instalados"
assert_not_contains "dry-run não chama xbps-install" "$TMP/dry-all.txt" "instalaria"
if [[ ! -e "$MARKER" ]]; then ok "dry-run não executa xbps-install"; else bad "dry-run executa xbps-install"; fi

# 6) --dry-run com ausentes: lista apenas os pacotes faltantes.
write_query_stub 'ii pkg-b-2.0_1 desc\n'
rm -f "$MARKER"
if PATH="$STUB:$PATH" VOID_NIRI_PKGS_FILE="$PKGS" \
    sh "$ROOT/install.sh" --dry-run --pkgs "$TEST_USER" > "$TMP/dry-missing.txt" 2>&1; then
    ok "dry-run com pacotes ausentes"
else
    bad "dry-run com pacotes ausentes"
fi
assert_contains "dry-run calcula 2 de 3 ausentes" "$TMP/dry-missing.txt" "instalaria 2 de 3"
assert_contains "dry-run mostra pré-voo de hardware" "$TMP/dry-missing.txt" "pré-voo de hardware (somente leitura"
assert_contains "dry-run informa sugestões sem instalar" "$TMP/dry-missing.txt" "sugestões não instalam nada automaticamente"
assert_contains "dry-run lista pkg-a" "$TMP/dry-missing.txt" "pkg-a"
assert_contains "dry-run lista pkg-c" "$TMP/dry-missing.txt" "pkg-c"
assert_not_contains "dry-run não lista pkg-b" "$TMP/dry-missing.txt" "pkg-b"
if [[ ! -e "$MARKER" ]]; then ok "dry-run com ausentes não executa xbps-install"; else bad "dry-run com ausentes executa xbps-install"; fi

# 7) --dry-run --all não altera nada e anuncia as etapas.
rm -f "$MARKER"
if PATH="$STUB:$PATH" VOID_NIRI_PKGS_FILE="$PKGS" \
    sh "$ROOT/install.sh" --dry-run --all "$TEST_USER" > "$TMP/dry-all-steps.txt" 2>&1; then
    ok "--dry-run --all"
else
    bad "--dry-run --all"
fi
assert_contains "--dry-run anuncia deploy" "$TMP/dry-all-steps.txt" "[dry-run] aplicaria dotfiles"
assert_contains "--dry-run anuncia system" "$TMP/dry-all-steps.txt" "[dry-run] aplicaria ajustes de sistema"
if [[ ! -e "$MARKER" ]]; then ok "--dry-run --all não chama xbps-install"; else bad "--dry-run --all chama xbps-install"; fi

# 7b) --dry-run com perfil aplica componentes do perfil e lista pacotes do perfil.
write_query_stub ''
rm -f "$MARKER"
if PATH="$STUB:$PATH" sh "$ROOT/install.sh" --dry-run --profile minimal "$TEST_USER" \
    > "$TMP/dry-profile.txt" 2>&1; then
    ok "--dry-run --profile minimal"
else
    bad "--dry-run --profile minimal"
fi
assert_contains "perfil minimal aplica deploy" "$TMP/dry-profile.txt" "[dry-run] aplicaria dotfiles"
assert_contains "perfil minimal aplica system" "$TMP/dry-profile.txt" "[dry-run] aplicaria ajustes de sistema"
assert_contains "perfil minimal lista pacotes do perfil" "$TMP/dry-profile.txt" "  - niri"
if [[ ! -e "$MARKER" ]]; then ok "--dry-run --profile não chama xbps-install"; else bad "--dry-run --profile chama xbps-install"; fi

# 8) Sem root, execução real é recusada.
if [[ "$(id -u)" -ne 0 ]]; then
    if sh "$ROOT/install.sh" --pkgs "$TEST_USER" > "$TMP/nonroot.txt" 2>&1; then
        bad "execução real sem root recusada"
    else
        ok "execução real sem root recusada"
    fi
    assert_contains "mensagem pede root" "$TMP/nonroot.txt" "rode como root"
fi

# 9) Como root: instala só os ausentes e é idempotente na segunda execução.
if [[ "$(id -u)" -eq 0 ]]; then
    write_query_stub 'ii pkg-b-2.0_1 desc\n'
    rm -f "$MARKER"
    if PATH="$STUB:$PATH" VOID_NIRI_PKGS_FILE="$PKGS" \
        sh "$ROOT/install.sh" --pkgs "$TEST_USER" > "$TMP/real1.txt" 2>&1; then
        ok "instalação real de pacotes ausentes"
    else
        bad "instalação real de pacotes ausentes"
    fi
    if [[ -f "$MARKER" ]]; then
        assert_contains "xbps-install recebe pkg-a" "$MARKER" "pkg-a"
        assert_contains "xbps-install recebe pkg-c" "$MARKER" "pkg-c"
        assert_not_contains "xbps-install não recebe pkg-b" "$MARKER" "pkg-b"
    else
        bad "xbps-install foi chamado"
    fi

    write_query_stub 'ii pkg-a-1.0_1 desc\nii pkg-b-2.0_1 desc\nii pkg-c-3.0_1 desc\n'
    rm -f "$MARKER"
    if PATH="$STUB:$PATH" VOID_NIRI_PKGS_FILE="$PKGS" \
        sh "$ROOT/install.sh" --pkgs "$TEST_USER" > "$TMP/real2.txt" 2>&1; then
        ok "segunda execução real"
    else
        bad "segunda execução real"
    fi
    assert_contains "segunda execução não instala nada" "$TMP/real2.txt" "nada a fazer"
    if [[ ! -e "$MARKER" ]]; then ok "segunda execução não chama xbps-install"; else bad "segunda execução chama xbps-install"; fi
fi

printf '\n==> %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
