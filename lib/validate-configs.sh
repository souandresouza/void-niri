#!/usr/bin/env bash
# =============================================================================
# lib/validate-configs.sh -- integra lib/validate-configs.py com callbacks
# =============================================================================
# Requer as variáveis VCFG_CONFIG_DIR, VCFG_ETC_DIR, VCFG_HOME e VCFG_PY, e as
# funções ok(), warn() e fail() definidas por quem faz o source.

validate_configs() {
    local out err rc=0
    out="$(mktemp)" || return 1
    err="$(mktemp)" || {
        rm -f -- "$out"
        return 1
    }

    python3 "$VCFG_PY" \
        --config-dir "$VCFG_CONFIG_DIR" \
        --etc-dir "$VCFG_ETC_DIR" \
        --home "$VCFG_HOME" > "$out" 2> "$err" || rc=$?

    local kind msg
    while IFS=$'\t' read -r kind msg; do
        [[ -n "${kind:-}" ]] || continue
        case "$kind" in
            OK) ok "$msg" ;;
            WARN) warn "$msg" ;;
            ERROR) fail "$msg" ;;
            *)
                fail "validação de configs: saída inesperada: $kind"
                ;;
        esac
    done < "$out"

    if [[ "$rc" -ne 0 ]]; then
        local first_err
        first_err="$(head -n 1 "$err" 2> /dev/null || true)"
        if [[ -n "$first_err" ]]; then
            fail "validação de configs falhou: $first_err"
        elif ! grep -q $'^ERROR\t' "$out"; then
            fail "validação de configs falhou sem detalhes (rc=$rc)"
        fi
    elif [[ -s "$err" ]]; then
        warn "validação de configs emitiu avisos internos: $(head -n 1 "$err")"
    fi

    rm -f -- "$out" "$err"
    return "$rc"
}
