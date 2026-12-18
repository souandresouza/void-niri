#!/usr/bin/env bash
set -euo pipefail

# Testes de --dry-run e --prune para deploy.sh.
# Roda em diretórios temporários (não toca no HOME real).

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

assert_eq() {
    local name="$1" got="$2" want="$3"
    if [[ "$got" == "$want" ]]; then ok "$name"; else bad "$name (got='$got' want='$want')"; fi
}

assert_exists() {
    local name="$1" path="$2"
    if [[ -e "$path" ]]; then ok "$name"; else bad "$name (missing: $path)"; fi
}

assert_not_exists() {
    local name="$1" path="$2"
    if [[ ! -e "$path" ]]; then ok "$name"; else bad "$name (should not exist: $path)"; fi
}

make_fixture() {
    TMP="$(mktemp -d)"
    REPO="$TMP/repo"
    HOME_DIR="$TMP/home"
    CONFIG="$HOME_DIR/.config"
    mkdir -p "$REPO/.config/niri" "$REPO/.config/wallpapers" "$REPO/.config/scripts" "$REPO/defaults" "$CONFIG/niri" "$CONFIG/wallpapers" "$CONFIG/scripts"
    cp "$ROOT/deploy.sh" "$REPO/deploy.sh"
    chmod +x "$REPO/deploy.sh"

    # repo content
    printf 'repo-config-v1\n' > "$REPO/.config/niri/config.kdl"
    printf 'repo-script-v1\n' > "$REPO/.config/scripts/tool.sh"
    printf 'default-wall\n' > "$REPO/.config/wallpapers/default-dark.png"
    printf 'repo-bash-v1\n' > "$REPO/.bashrc"
    printf 'repo-mime-v1\n' > "$REPO/.config/mimeapps.list"

    # live content (different mtime/size so rsync detects changes)
    printf 'live-config-version-longer\n' > "$CONFIG/niri/config.kdl"
    printf 'live-script-version-longer\n' > "$CONFIG/scripts/tool.sh"
    printf 'extra-live\n' > "$CONFIG/niri/extra.txt"
    printf 'default-wall\n' > "$CONFIG/wallpapers/default-dark.png"
    printf 'personal-wall\n' > "$CONFIG/wallpapers/myphoto.png"
    printf 'live-bash-version-longer\n' > "$HOME_DIR/.bashrc"
    printf 'live-mime-version-longer\n' > "$CONFIG/mimeapps.list"
    # ensure distinct mtimes
    touch -d '2020-01-01' "$REPO/.config/niri/config.kdl" "$REPO/.config/scripts/tool.sh" "$REPO/.bashrc" "$REPO/.config/mimeapps.list"
    touch -d '2024-01-01' "$CONFIG/niri/config.kdl" "$CONFIG/scripts/tool.sh" "$HOME_DIR/.bashrc" "$CONFIG/mimeapps.list"
}

run_deploy() {
    # Run deploy.sh in fixture environment.
    (cd "$REPO" && HOME="$HOME_DIR" XDG_CONFIG_HOME="$CONFIG" XDG_CACHE_HOME="$HOME_DIR/.cache" bash ./deploy.sh "$@")
}

cleanup() { [[ -n "${TMP:-}" && -d "$TMP" ]] && rm -rf "$TMP"; }
trap cleanup EXIT

# 1) --dry-run push: no changes to destination
make_fixture
out="$(run_deploy --dry-run 2>&1 || true)"
assert_eq "dry-run push keeps live config" "$(cat "$CONFIG/niri/config.kdl")" "live-config-version-longer"
assert_eq "dry-run push keeps extra file" "$(cat "$CONFIG/niri/extra.txt")" "extra-live"
assert_eq "dry-run push keeps home file" "$(cat "$HOME_DIR/.bashrc")" "live-bash-version-longer"
assert_not_exists "dry-run push creates no backup dir" "$HOME_DIR/.cache/void-niri/backups"
if [[ "$out" == *"Copiando"* || "$out" == *"Copiaria"* ]]; then ok "dry-run push reports actions"; else bad "dry-run push reports actions"; fi

# 2) --dry-run pull: no changes to repo
make_fixture
out="$(run_deploy --pull --dry-run 2>&1 || true)"
assert_eq "dry-run pull keeps repo config" "$(cat "$REPO/.config/niri/config.kdl")" "repo-config-v1"
assert_eq "dry-run pull keeps repo bashrc" "$(cat "$REPO/.bashrc")" "repo-bash-v1"
assert_not_exists "dry-run pull creates no backup dir" "$HOME_DIR/.cache/void-niri/backups"

# 3) --prune push: removes extra file in dest but not wallpapers; backs up
make_fixture
run_deploy --prune > /tmp/deploy-test-prune.log 2>&1 || {
    bad "prune push exits ok"
    cat /tmp/deploy-test-prune.log
}
assert_eq "prune push updates managed file" "$(cat "$CONFIG/niri/config.kdl")" "repo-config-v1"
assert_not_exists "prune push removes extra non-wallpaper file" "$CONFIG/niri/extra.txt"
assert_exists "prune push keeps personal wallpaper" "$CONFIG/wallpapers/myphoto.png"
assert_eq "prune push keeps default wallpaper" "$(cat "$CONFIG/wallpapers/default-dark.png")" "default-wall"
# backup of replaced/removed content should exist
backup_root="$HOME_DIR/.cache/void-niri/backups"
if [[ -n "$(find "$backup_root" -type f -print -quit)" ]]; then ok "prune push creates backups"; else bad "prune push creates backups"; fi
# removed extra.txt should be backed up by rsync --backup --delete
if [[ -n "$(find "$backup_root" -type f -name 'extra.txt' -print -quit)" ]]; then ok "prune push backs up removed file"; else bad "prune push backs up removed file"; fi
bak_cfg="$(find "$backup_root" -type f -path '*/niri/config.kdl' -print -quit)"
if [[ -n "$bak_cfg" && "$(cat "$bak_cfg")" == "live-config-version-longer" ]]; then
    ok "prune push backup preserves old config"
else
    bad "prune push backup preserves old config"
fi

# 4) --dry-run --prune push: reports but does not delete
make_fixture
run_deploy --dry-run --prune > /tmp/deploy-test-dryprune.log 2>&1 || { bad "dry-run prune exits ok"; }
assert_exists "dry-run prune keeps extra file" "$CONFIG/niri/extra.txt"
assert_eq "dry-run prune keeps live config" "$(cat "$CONFIG/niri/config.kdl")" "live-config-version-longer"
assert_exists "dry-run prune keeps personal wallpaper" "$CONFIG/wallpapers/myphoto.png"

# 5) pull creates backup of repo files before overwriting
make_fixture
run_deploy --pull > /tmp/deploy-test-pull.log 2>&1 || {
    bad "pull exits ok"
    cat /tmp/deploy-test-pull.log
}
assert_eq "pull updates repo config" "$(cat "$REPO/.config/niri/config.kdl")" "live-config-version-longer"
assert_eq "pull updates repo bashrc" "$(cat "$REPO/.bashrc")" "live-bash-version-longer"
backup_root="$HOME_DIR/.cache/void-niri/backups"
if [[ -n "$(find "$backup_root" -path '*/repo/*' -type f -print -quit)" ]]; then ok "pull creates repo backups"; else bad "pull creates repo backups"; fi
bak_pull="$(find "$backup_root" -type f -path '*/repo/niri/config.kdl' -print -quit)"
if [[ -n "$bak_pull" && "$(cat "$bak_pull")" == "repo-config-v1" ]]; then
    ok "pull backup preserves old repo config"
else
    bad "pull backup preserves old repo config"
fi

# 6) --prune is rejected with --pull
make_fixture
if run_deploy --pull --prune > /tmp/deploy-test-bad.log 2>&1; then bad "--pull --prune rejected"; else ok "--pull --prune rejected"; fi

# 7) --rollback: plano/dry-run, validação e restauração integral (push).
make_fixture
printf 'arquivo-novo\n' > "$REPO/.config/niri/new-file.txt"
mkdir -p "$REPO/.config/niri/newdir"
printf 'aninhado\n' > "$REPO/.config/niri/newdir/nested.txt"
run_deploy > /tmp/deploy-test-rb-push.log 2>&1 || bad "push para rollback"
id="$(find "$HOME_DIR/.cache/void-niri/backups" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | head -n 1)"
if [[ -n "$id" ]]; then ok "push gera backup identificável"; else bad "push gera backup identificável"; fi
assert_exists "push cria arquivo novo" "$CONFIG/niri/new-file.txt"
assert_exists "push cria diretório novo" "$CONFIG/niri/newdir/nested.txt"

out="$(run_deploy --rollback "$id" --dry-run 2>&1)" || bad "--rollback --dry-run sai 0"
if [[ "$out" == *"removeria arquivo"* && "$out" == *"restauraria"* && "$out" == *"dry-run"* ]]; then
    ok "--rollback --dry-run mostra plano"
else
    bad "--rollback --dry-run mostra plano"
fi
assert_exists "dry-run rollback preserva arquivo novo" "$CONFIG/niri/new-file.txt"
assert_eq "dry-run rollback preserva config atual" "$(cat "$CONFIG/niri/config.kdl")" "repo-config-v1"

if run_deploy --rollback "$id" < /dev/null > /tmp/deploy-test-rb-noyes.log 2>&1; then
    bad "--rollback sem --yes pede confirmação"
else
    ok "--rollback sem --yes pede confirmação"
fi
assert_eq "rollback não confirmado não altera config" "$(cat "$CONFIG/niri/config.kdl")" "repo-config-v1"

if run_deploy --rollback "$id" --yes > /tmp/deploy-test-rb-yes.log 2>&1; then
    ok "--rollback --yes restaura backup"
else
    bad "--rollback --yes restaura backup"
    cat /tmp/deploy-test-rb-yes.log >&2
fi
assert_eq "rollback restaura config anterior" "$(cat "$CONFIG/niri/config.kdl")" "live-config-version-longer"
assert_eq "rollback restaura bashrc anterior" "$(cat "$HOME_DIR/.bashrc")" "live-bash-version-longer"
assert_eq "rollback restaura mimeapps anterior" "$(cat "$CONFIG/mimeapps.list")" "live-mime-version-longer"
assert_eq "rollback restaura script anterior" "$(cat "$CONFIG/scripts/tool.sh")" "live-script-version-longer"
assert_not_exists "rollback remove arquivo novo" "$CONFIG/niri/new-file.txt"
assert_not_exists "rollback remove aninhado novo" "$CONFIG/niri/newdir/nested.txt"
assert_not_exists "rollback remove diretório novo vazio" "$CONFIG/niri/newdir"
assert_exists "rollback preserva arquivo não gerenciado" "$CONFIG/niri/extra.txt"

if run_deploy --rollback nao-existe --yes > /tmp/deploy-test-rb-invalid.log 2>&1; then
    bad "rollback rejeita ID inexistente"
else
    ok "rollback rejeita ID inexistente"
fi
if run_deploy --rollback ../fora --yes > /tmp/deploy-test-rb-traversal.log 2>&1; then
    bad "rollback rejeita path traversal"
else
    ok "rollback rejeita path traversal"
fi

# 8) --rollback de um --pull restaura o repo e remove arquivos novos do repo.
make_fixture
run_deploy --pull > /tmp/deploy-test-rb-pull.log 2>&1 || bad "pull para rollback"
id="$(find "$HOME_DIR/.cache/void-niri/backups" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | head -n 1)"
if [[ -n "$id" ]]; then ok "pull gera backup identificável"; else bad "pull gera backup identificável"; fi
assert_eq "pull atualiza repo" "$(cat "$REPO/.config/niri/config.kdl")" "live-config-version-longer"
assert_exists "pull copia arquivo extra para repo" "$REPO/.config/niri/extra.txt"
if run_deploy --rollback "$id" --yes > /tmp/deploy-test-rb-pull-yes.log 2>&1; then
    ok "rollback de pull restaura repo"
else
    bad "rollback de pull restaura repo"
    cat /tmp/deploy-test-rb-pull-yes.log >&2
fi
assert_eq "rollback de pull restaura config do repo" "$(cat "$REPO/.config/niri/config.kdl")" "repo-config-v1"
assert_eq "rollback de pull restaura bashrc do repo" "$(cat "$REPO/.bashrc")" "repo-bash-v1"
assert_not_exists "rollback de pull remove arquivo criado no repo" "$REPO/.config/niri/extra.txt"

printf '\n==> %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
