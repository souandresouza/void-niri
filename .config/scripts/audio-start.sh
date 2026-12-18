#!/usr/bin/env bash
# Garante a stack de áudio da sessão (PipeWire/WirePlumber) ativa.
#
# Chamado no autostart do compositor. É idempotente: se os processos já estiverem
# rodando, não faz nada. Não depende de systemd (Void usa runit);
# o PipeWire-Pulse sobe o servidor PulseAudio em $XDG_RUNTIME_DIR/pulse/native,
# que é o que pactl/paplay e os apps usam.
set -u

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

start() {
    local name="$1"
    shift

    pgrep -x "$name" > /dev/null 2>&1 && return 0
    setsid -f "$@" > /dev/null 2>&1 || true
}

start pipewire pipewire

# Espera o socket principal do PipeWire aparecer antes de subir o resto.
for _ in $(seq 1 50); do
    [ -S "$XDG_RUNTIME_DIR/pipewire-0" ] && break
    sleep 0.1
done

start wireplumber wireplumber
start pipewire-pulse pipewire-pulse

exit 0
