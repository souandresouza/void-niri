#!/usr/bin/env bash
# Garante config padrão do fastfetch; usa as cores do terminal (não reescreve tema).
# O fastfetch usa as cores do terminal (paleta do wal), então não precisa
# regerar tema. Apenas garante um config padrão se não existir, sem
# sobrescrever personalizações do usuário.

set -eu

CONFIG_DIR="$HOME/.config/fastfetch"
CONFIG_FILE="$CONFIG_DIR/config.jsonc"

mkdir -p "$CONFIG_DIR"

if [[ -f "$CONFIG_FILE" ]]; then
    echo "fastfetch: config existente preservado em $CONFIG_FILE"
    exit 0
fi

cat > "$CONFIG_FILE" << 'EOF'
{
    "$schema": "https://github.com/fastfetch-cli/fastfetch/raw/dev/doc/json_schema.json",
    "display": {
        "separator": "  "
    },
    "logo": {
        "type": "builtin",
        "source": "void",
        "padding": {
            "top": 0,
            "left": 1,
            "right": 2
        }
    },
    "modules": [
        "title",
        "separator",
        "os",
        "host",
        "kernel",
        "uptime",
        "packages",
        "shell",
        "display",
        "wm",
        "terminal",
        "cpu",
        "gpu",
        "memory",
        "swap",
        "disk",
        "localip",
        "break",
        "colors"
    ]
}
EOF

echo "fastfetch: config padrão criado em $CONFIG_FILE"
