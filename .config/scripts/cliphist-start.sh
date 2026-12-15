#!/usr/bin/env bash
# =============================================================================
# cliphist-start.sh -- inicia o watcher do cliphist uma vez por sessão
# =============================================================================
# O SUPER+V (clipboard.sh) lê o histórico do cliphist. Sem este watcher, nada
# é gravado e o histórico fica vazio.
#
# Void usa runit (sem systemd): inicia o watcher direto; o pgrep evita
# duplicar caso ele já esteja rodando.

set -u

if pgrep -f 'wl-paste --watch cliphist store' >/dev/null 2>&1; then
    exit 0
fi

exec wl-paste --watch cliphist store
