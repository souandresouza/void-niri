#!/usr/bin/env python3
"""Validação estrutural e testes seguros das configurações do void-niri.

Saída: uma linha por resultado no formato ``TIPO<TAB>mensagem`` com TIPO em
OK, WARN ou ERROR. Código de saída 0 se não houver ERROR.
"""

from __future__ import annotations

import argparse
import configparser
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

try:
    import tomllib
except ImportError:  # Python < 3.11
    tomllib = None

OK = "OK"
WARN = "WARN"
ERROR = "ERROR"


_ERRORS = 0


def emit(kind: str, message: str) -> None:
    global _ERRORS
    if kind == ERROR:
        _ERRORS += 1
    print(f"{kind}\t{message}")


def strip_comments(
    text: str,
    *,
    line_comments: tuple[str, ...] = ("//",),
    block_comments: bool = True,
    quotes: tuple[str, ...] = ('"',),
) -> tuple[str, str | None]:
    """Remove comentários preservando strings e quebras de linha."""
    out: list[str] = []
    i = 0
    n = len(text)
    quote: str | None = None
    escaped = False
    while i < n:
        c = text[i]
        if quote is not None:
            out.append(c)
            if escaped:
                escaped = False
            elif c == "\\":
                escaped = True
            elif c == quote:
                quote = None
            i += 1
            continue
        if c in quotes:
            quote = c
            out.append(c)
            i += 1
            continue
        matched_line = False
        for lc in line_comments:
            if text.startswith(lc, i):
                while i < n and text[i] != "\n":
                    out.append(" ")
                    i += 1
                matched_line = True
                break
        if matched_line:
            continue
        if block_comments and text.startswith("/*", i):
            end = text.find("*/", i + 2)
            if end == -1:
                while i < n:
                    out.append("\n" if text[i] == "\n" else " ")
                    i += 1
                return "".join(out), "comentário /* sem fechamento */"
            chunk = text[i : end + 2]
            out.append("".join("\n" if ch == "\n" else " " for ch in chunk))
            i = end + 2
            continue
        out.append(c)
        i += 1
    if quote is not None:
        return "".join(out), "string sem fechamento"
    return "".join(out), None


def strip_trailing_commas(text: str) -> str:
    out = list(text)
    i = 0
    n = len(text)
    quote: str | None = None
    escaped = False
    while i < n:
        c = text[i]
        if quote is not None:
            if escaped:
                escaped = False
            elif c == "\\":
                escaped = True
            elif c == quote:
                quote = None
            i += 1
            continue
        if c == '"':
            quote = c
            i += 1
            continue
        if c == ",":
            j = i + 1
            while j < n and text[j] in " \t\r\n":
                j += 1
            if j < n and text[j] in "}]":
                out[i] = " "
        i += 1
    return "".join(out)


def balanced(text: str, *, quotes: tuple[str, ...] = ('"', "'")) -> str | None:
    pairs = {"}": "{", "]": "[", ")": "("}
    stack: list[str] = []
    quote: str | None = None
    escaped = False
    for c in text:
        if quote is not None:
            if escaped:
                escaped = False
            elif c == "\\":
                escaped = True
            elif c == quote:
                quote = None
            continue
        if c in quotes:
            quote = c
            continue
        if c in "{[(":
            stack.append(c)
        elif c in "}])":
            if not stack or stack[-1] != pairs[c]:
                return f"fechamento inesperado: {c}"
            stack.pop()
    if quote is not None:
        return "string sem fechamento"
    if stack:
        return f"bloco sem fechamento: {stack[-1]}"
    return None


def resolve_ref(raw: str, config_dir: Path, home: Path) -> Path:
    home_s = str(home)
    value = raw.replace("${HOME}", home_s).replace("$HOME", home_s)
    value = value.replace("${XDG_CONFIG_HOME}", str(config_dir))
    if value.startswith("~/.config/"):
        return config_dir / value[len("~/.config/") :]
    cfg_home = home_s.rstrip("/") + "/.config/"
    if value.startswith(cfg_home):
        return config_dir / value[len(cfg_home) :]
    if value.startswith("~/"):
        return home / value[2:]
    return Path(value)


def validate_waybar(config_dir: Path) -> None:
    cfg = config_dir / "waybar" / "config.jsonc"
    if not cfg.is_file():
        emit(ERROR, f"config da Waybar ausente: {cfg}")
        return
    text = cfg.read_text(encoding="utf-8")
    clean, err = strip_comments(text, line_comments=("//",), block_comments=True, quotes=('"',))
    if err:
        emit(ERROR, f"Waybar config.jsonc inválida: {err} ({cfg})")
        return
    clean = strip_trailing_commas(clean)
    try:
        data = json.loads(clean)
    except json.JSONDecodeError as exc:
        emit(ERROR, f"Waybar config.jsonc inválida: {exc.msg} (linha {exc.lineno}, coluna {exc.colno})")
        return
    if not isinstance(data, dict):
        emit(ERROR, "Waybar config.jsonc: objeto JSON raiz esperado")
        return
    problems = 0
    for key in ("modules-left", "modules-center", "modules-right"):
        mods = data.get(key)
        if mods is not None and not isinstance(mods, list):
            emit(ERROR, f"Waybar config.jsonc: {key} deve ser uma lista")
            problems += 1
            continue
        if isinstance(mods, list):
            for mod in mods:
                if not isinstance(mod, str):
                    emit(ERROR, f"Waybar config.jsonc: módulo inválido em {key}: {mod!r}")
                    problems += 1
                elif mod.startswith("custom/") and mod not in data:
                    emit(ERROR, f"Waybar config.jsonc: módulo {mod} sem bloco de configuração")
                    problems += 1
    if problems == 0:
        emit(OK, f"config da Waybar JSONC válida: {cfg}")

    css = config_dir / "waybar" / "style.css"
    if css.is_file():
        css_text = css.read_text(encoding="utf-8")
        css_clean, css_err = strip_comments(
            css_text, line_comments=(), block_comments=True, quotes=('"', "'")
        )
        if css_err:
            emit(ERROR, f"Waybar style.css inválido: {css_err}")
        else:
            bal = balanced(css_clean)
            if bal:
                emit(ERROR, f"Waybar style.css inválido: {bal}")
            else:
                emit(OK, f"estilo da Waybar válido: {css}")
    else:
        emit(WARN, f"style.css da Waybar ausente: {css}")


def validate_rofi(config_dir: Path, home: Path) -> None:
    rofi_dir = config_dir / "rofi"
    cfg = rofi_dir / "config.rasi"
    colors = rofi_dir / "colors.rasi"
    problems = 0
    for path, is_colors in ((cfg, False), (colors, True)):
        if not path.is_file():
            emit(ERROR, f"config do Rofi ausente: {path}")
            problems += 1
            continue
        text = path.read_text(encoding="utf-8")
        clean, err = strip_comments(text, line_comments=("//",), block_comments=True, quotes=('"', "'"))
        if err:
            emit(ERROR, f"config do Rofi inválida ({path.name}): {err}")
            problems += 1
            continue
        bal = balanced(clean)
        if bal:
            emit(ERROR, f"config do Rofi inválida ({path.name}): {bal}")
            problems += 1
            continue
        if is_colors:
            if not re.search(r"(?m)^\s*[A-Za-z_][A-Za-z0-9_-]*\s*:", clean):
                emit(ERROR, f"colors.rasi sem variáveis de cor: {path}")
                problems += 1
                continue
        else:
            if not re.search(r"\bconfiguration\s*\{", clean):
                emit(ERROR, f"config.rasi sem bloco configuration: {path}")
                problems += 1
                continue
            for match in re.finditer(r'@theme\s+"([^"]+)"', clean):
                ref = resolve_ref(match.group(1), config_dir, home)
                if not ref.is_file():
                    emit(ERROR, f"config.rasi referencia tema inexistente: {match.group(1)} -> {ref}")
                    problems += 1
            for match in re.finditer(r'@import\s+"([^"]+)"', clean):
                ref = resolve_ref(match.group(1), config_dir, home)
                if not ref.is_file():
                    emit(ERROR, f"config.rasi referencia import inexistente: {match.group(1)} -> {ref}")
                    problems += 1
    if problems == 0:
        emit(OK, f"configurações do Rofi válidas (estrutura): {cfg}")

    # Validação oficial do parser do Rofi quando disponível no layout instalado.
    installed_layout = False
    try:
        installed_layout = (home / ".config").resolve() == config_dir.resolve()
    except OSError:
        installed_layout = False
    if cfg.is_file() and installed_layout and shutil.which("rofi"):
        env = os.environ.copy()
        env["HOME"] = str(home)
        env["XDG_CONFIG_HOME"] = str(config_dir)
        try:
            proc = subprocess.run(
                ["rofi", "-config", str(cfg), "-dump-config"],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.PIPE,
                text=True,
                timeout=10,
                env=env,
            )
            if proc.returncode == 0:
                emit(OK, f"config do Rofi aceita pelo rofi -dump-config: {cfg}")
            else:
                detail = (proc.stderr or "").strip().splitlines()
                suffix = f" ({detail[0]})" if detail else ""
                emit(ERROR, f"config do Rofi rejeitada por rofi -dump-config{suffix}")
        except (OSError, subprocess.TimeoutExpired) as exc:
            emit(ERROR, f"falha ao executar rofi -dump-config: {exc}")


def validate_greetd(etc_dir: Path) -> None:
    cfg = etc_dir / "greetd" / "config.toml"
    if not cfg.is_file():
        emit(ERROR, f"config do greetd ausente: {cfg}")
        return
    try:
        text = cfg.read_text(encoding="utf-8")
    except OSError as exc:
        emit(ERROR, f"config do greetd ilegível: {exc}")
        return
    if tomllib is None:
        emit(WARN, "tomllib indisponível; validação TOML do greetd pulada")
    else:
        try:
            data = tomllib.loads(text)
        except tomllib.TOMLDecodeError as exc:
            emit(ERROR, f"config do greetd inválida (TOML): {exc}")
            return
        problems = 0
        default = data.get("default_session")
        if not isinstance(default, dict):
            emit(ERROR, "config do greetd: seção [default_session] ausente")
            problems += 1
        else:
            for key in ("command", "user"):
                value = default.get(key)
                if not isinstance(value, str) or not value.strip():
                    emit(ERROR, f"config do greetd: default_session.{key} ausente/vazio")
                    problems += 1
        initial = data.get("initial_session")
        if initial is not None:
            if not isinstance(initial, dict):
                emit(ERROR, "config do greetd: [initial_session] inválida")
                problems += 1
            else:
                for key in ("command", "user"):
                    value = initial.get(key)
                    if not isinstance(value, str) or not value.strip():
                        emit(ERROR, f"config do greetd: initial_session.{key} ausente/vazio")
                        problems += 1
        terminal = data.get("terminal")
        if isinstance(terminal, dict) and "vt" in terminal and not isinstance(terminal["vt"], int):
            emit(ERROR, "config do greetd: terminal.vt deve ser inteiro")
            problems += 1
        if problems == 0:
            emit(OK, f"config do greetd válida (TOML): {cfg}")

    if shutil.which("greetd"):
        try:
            proc = subprocess.run(
                ["greetd", "--check-config", "-c", str(cfg)],
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                timeout=10,
            )
            if proc.returncode == 0:
                emit(OK, f"config do greetd aceita por greetd --check-config: {cfg}")
            else:
                detail = (proc.stderr or proc.stdout or "").strip().splitlines()
                suffix = f" ({detail[0]})" if detail else ""
                emit(ERROR, f"config do greetd rejeitada por greetd --check-config{suffix}")
        except (OSError, subprocess.TimeoutExpired) as exc:
            emit(ERROR, f"falha ao executar greetd --check-config: {exc}")


def parse_ini(path: Path) -> tuple[configparser.ConfigParser | None, str | None]:
    parser = configparser.ConfigParser(interpolation=None, strict=False)
    parser.optionxform = str  # type: ignore[assignment]
    try:
        parser.read_string(path.read_text(encoding="utf-8"))
    except (OSError, configparser.Error) as exc:
        return None, str(exc)
    return parser, None


def validate_portals(config_dir: Path, etc_dir: Path, home: Path) -> None:
    niri_cfg = etc_dir / "xdg" / "xdg-desktop-portal" / "niri-portals.conf"
    if not niri_cfg.is_file():
        emit(ERROR, f"portal do Niri ausente: {niri_cfg}")
    else:
        parser, err = parse_ini(niri_cfg)
        if parser is None:
            emit(ERROR, f"config de portais inválida ({niri_cfg}): {err}")
        elif not parser.has_section("preferred"):
            emit(ERROR, f"portal sem seção [preferred]: {niri_cfg}")
        else:
            section = parser["preferred"]
            problems = 0
            if not section:
                emit(ERROR, f"portal [preferred] vazio: {niri_cfg}")
                problems += 1
            if "default" not in section:
                emit(ERROR, f"portal sem chave default em [preferred]: {niri_cfg}")
                problems += 1
            for key, value in section.items():
                if not key or not value.strip():
                    emit(ERROR, f"portal com entrada vazia: {key!r}={value!r}")
                    problems += 1
                    continue
                for backend in value.split(";"):
                    backend = backend.strip()
                    if backend and not re.fullmatch(r"[A-Za-z0-9_-]+", backend):
                        emit(ERROR, f"portal backend inválido para {key}: {backend}")
                        problems += 1
            if problems == 0:
                emit(OK, f"config de portais do Niri válida: {niri_cfg}")

    wlr_cfg = config_dir / "xdg-desktop-portal-wlr" / "config"
    if not wlr_cfg.is_file():
        emit(ERROR, f"config do xdg-desktop-portal-wlr ausente: {wlr_cfg}")
        return
    parser, err = parse_ini(wlr_cfg)
    if parser is None:
        emit(ERROR, f"config do portal wlr inválida ({wlr_cfg}): {err}")
        return
    if not parser.has_section("screencast"):
        emit(ERROR, f"portal wlr sem seção [screencast]: {wlr_cfg}")
        return
    section = parser["screencast"]
    chooser_type = section.get("chooser_type", "").strip()
    chooser_cmd = section.get("chooser_cmd", "").strip()
    problems = 0
    if not chooser_type:
        emit(ERROR, f"portal wlr: screencast.chooser_type vazio ({wlr_cfg})")
        problems += 1
    if not chooser_cmd:
        emit(ERROR, f"portal wlr: screencast.chooser_cmd vazio ({wlr_cfg})")
        problems += 1
    else:
        expanded = chooser_cmd
        expanded = expanded.replace("${HOME}", str(home)).replace("$HOME", str(home))
        if expanded.startswith("~/.config/"):
            expanded = str(config_dir / expanded[len("~/.config/") :])
        elif expanded.startswith("~/"):
            expanded = str(home / expanded[2:])
        pieces = expanded.split()
        target = resolve_ref(pieces[0], config_dir, home) if pieces else Path("")
        if not target.is_file() or not os.access(target, os.X_OK):
            emit(ERROR, f"portal wlr: chooser_cmd ausente/não executável: {pieces[0] if pieces else chooser_cmd}")
            problems += 1
    if problems == 0:
        emit(OK, f"config do portal xdg-desktop-portal-wlr válida: {wlr_cfg}")


def validate_autostart(config_dir: Path) -> None:
    autostart = config_dir / "autostart"
    entries = sorted(autostart.glob("*.desktop")) if autostart.is_dir() else []
    if not entries:
        emit(OK, "autostart: nenhum arquivo .desktop")
        return
    problems = 0
    warnings = 0
    for entry in entries:
        parser, err = parse_ini(entry)
        if parser is None:
            emit(ERROR, f"autostart inválido ({entry.name}): {err}")
            problems += 1
            continue
        if not parser.has_section("Desktop Entry"):
            emit(ERROR, f"autostart sem [Desktop Entry]: {entry.name}")
            problems += 1
            continue
        section = parser["Desktop Entry"]
        for key in ("Type", "Name", "Exec"):
            if not section.get(key, "").strip():
                emit(ERROR, f"autostart {entry.name}: chave {key} ausente")
                problems += 1
        exec_line = section.get("Exec", "").strip()
        if exec_line:
            try:
                tokens = shlex.split(exec_line)
            except ValueError as exc:
                emit(ERROR, f"autostart {entry.name}: Exec inválido ({exc})")
                problems += 1
                tokens = []
            while tokens and re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*=.*", tokens[0]):
                tokens.pop(0)
            if tokens and tokens[0] in ("env", "command", "exec"):
                tokens.pop(0)
                while tokens and tokens[0].startswith("-"):
                    tokens.pop(0)
                while tokens and re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*=.*", tokens[0]):
                    tokens.pop(0)
            if tokens:
                cmd = tokens[0]
                if not (shutil.which(cmd) or (cmd.startswith("/") and os.access(cmd, os.X_OK))):
                    emit(WARN, f"autostart {entry.name}: executável ausente no PATH: {cmd}")
                    warnings += 1
    if problems == 0:
        extra = f" ({warnings} aviso(s) de executável)" if warnings else ""
        emit(OK, f"arquivos de autostart válidos: {len(entries)}{extra}")


def extract_spawn_calls(text: str) -> list[tuple[str, str]]:
    clean, _ = strip_comments(text, line_comments=("//",), block_comments=True, quotes=())
    pattern = re.compile(
        r"(?<![\w-])(spawn-sh-at-startup|spawn-at-startup|spawn-sh|spawn)"
        r"\s+((?:\"(?:[^\"\\]|\\.)*\")|(?:#+\"(?:.|\n)*?\"#+))"
    )
    calls: list[tuple[str, str]] = []
    for match in pattern.finditer(clean):
        kind = match.group(1)
        raw = match.group(2)
        if raw.startswith("#"):
            opens = len(raw) - len(raw.lstrip("#"))
            raw = raw[opens:-opens]
            value = raw[1:-1]
        else:
            value = raw[1:-1].replace('\\"', '"').replace("\\\\", "\\")
        calls.append((kind, value))
    return calls


SHELL_BUILTINS = {
    ".",
    "cd",
    "command",
    "echo",
    "eval",
    "exec",
    "exit",
    "export",
    "false",
    "printf",
    "read",
    "set",
    "shift",
    "source",
    "test",
    "trap",
    "true",
    "umask",
    "unset",
    "wait",
}


def shell_segments(command: str) -> list[list[str]] | None:
    lexer = shlex.shlex(command, posix=True, punctuation_chars=";&|")
    lexer.whitespace_split = True
    lexer.commenters = ""
    try:
        tokens = list(lexer)
    except ValueError:
        return None
    segments: list[list[str]] = []
    current: list[str] = []
    for token in tokens:
        if token and all(ch in ";&|" for ch in token):
            if current:
                segments.append(current)
                current = []
            continue
        current.append(token)
    if current:
        segments.append(current)
    return segments


def check_executable(
    token: str,
    *,
    label: str,
    shell_cmd: bool,
    config_dir: Path,
    home: Path,
    seen: set[tuple[str, str]],
) -> int:
    """Valida um comando; retorna 1 se foi verificado."""
    if shell_cmd:
        segments = shell_segments(token)
        if segments is None:
            emit(ERROR, f"{label}: comando shell inválido: {token}")
            return 0
    else:
        segments = [[token]]
    checked = 0
    for segment in segments:
        tokens = list(segment)
        while tokens and re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*=.*", tokens[0]):
            tokens.pop(0)
        while tokens and tokens[0] in ("env", "command", "exec", "nohup", "time"):
            wrapper = tokens.pop(0)
            if wrapper == "command":
                while tokens and tokens[0].startswith("-"):
                    tokens.pop(0)
                continue
            if wrapper == "env":
                while tokens and (tokens[0].startswith("-") or "=" in tokens[0]):
                    tokens.pop(0)
                continue
            if wrapper == "time":
                while tokens and tokens[0].startswith("-"):
                    tokens.pop(0)
                continue
        if not tokens:
            continue
        original = tokens[0]
        if original in SHELL_BUILTINS:
            continue
        if any(marker in original for marker in ("$", "`")) and not (
            original.startswith("$HOME/") or original.startswith("${HOME}/")
        ):
            key = ("warn", f"{label} usa variável não verificável: {original}")
            if key not in seen:
                seen.add(key)
                emit(WARN, f"{label} usa variável não verificável: {original}")
            continue
        expanded = original.replace("${HOME}", str(home)).replace("$HOME", str(home))
        is_config_path = (
            original.startswith("~/.config/")
            or original.startswith("$HOME/.config/")
            or original.startswith("${HOME}/.config/")
        )
        if expanded.startswith("~/"):
            path = home / expanded[2:]
            if expanded.startswith("~/.config/"):
                path = config_dir / expanded[len("~/.config/") :]
        elif expanded.startswith(str(home).rstrip("/") + "/.config/"):
            prefix = str(home).rstrip("/") + "/.config/"
            path = config_dir / expanded[len(prefix) :]
        elif expanded.startswith("/") or "/" in expanded:
            path = Path(expanded)
        else:
            path = None
        dedup_key = (label, original)
        if dedup_key in seen:
            continue
        seen.add(dedup_key)
        checked += 1
        if path is None:
            if not shutil.which(original):
                name = "atalho" if label == "atalho" else "startup"
                emit(WARN, f"comando de {name} ausente no PATH: {original}")
            continue
        if not path.is_file() or not os.access(path, os.X_OK):
            if is_config_path:
                emit(ERROR, f"{label} aponta para script ausente/não executável: {original}")
            else:
                emit(WARN, f"{label} aponta para executável ausente: {original}")
    return checked


def validate_niri(config_dir: Path, home: Path) -> None:
    cfg = config_dir / "niri" / "config.kdl"
    if not cfg.is_file():
        emit(ERROR, f"config do Niri ausente: {cfg}")
        return
    text = cfg.read_text(encoding="utf-8")
    clean, err = strip_comments(text, line_comments=("//",), block_comments=True, quotes=('"',))
    bal = err or balanced(clean, quotes=('"',))
    if bal:
        emit(ERROR, f"config do Niri inválida (estrutura KDL): {bal}")
    if shutil.which("niri"):
        try:
            proc = subprocess.run(
                ["niri", "validate", "-c", str(cfg)],
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                timeout=15,
            )
            if proc.returncode == 0:
                emit(OK, f"config do Niri válida (niri validate): {cfg}")
            else:
                detail = (proc.stderr or proc.stdout or "").strip().splitlines()
                suffix = f" ({detail[0]})" if detail else ""
                emit(ERROR, f"config do Niri inválida (niri validate){suffix}")
        except (OSError, subprocess.TimeoutExpired) as exc:
            emit(ERROR, f"falha ao executar niri validate: {exc}")
    elif not bal:
        emit(WARN, "niri não encontrado; validação oficial pulada (estrutura equilibrada)")
        emit(OK, f"estrutura da config do Niri equilibrada: {cfg}")

    calls = extract_spawn_calls(text)
    if not calls:
        emit(WARN, "nenhum spawn encontrado no config.kdl")
        return
    seen: set[tuple[str, str]] = set()
    checked = 0
    syntax_cache: dict[str, bool] = {}
    for kind, command in calls:
        shell_cmd = kind.startswith("spawn-sh")
        label = "startup" if kind.endswith("at-startup") else "atalho"
        if shell_cmd and command not in syntax_cache:
            shell = shutil.which("bash") or shutil.which("sh") or "sh"
            try:
                proc = subprocess.run(
                    [shell, "-n", "-c", command],
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    text=True,
                    timeout=5,
                )
                syntax_cache[command] = proc.returncode == 0
                if proc.returncode != 0:
                    detail = (proc.stderr or "").strip().splitlines()
                    suffix = f" ({detail[0]})" if detail else ""
                    emit(ERROR, f"{label} com sintaxe shell inválida{suffix}: {command}")
            except (OSError, subprocess.TimeoutExpired) as exc:
                syntax_cache[command] = False
                emit(ERROR, f"falha ao validar sintaxe shell de {label}: {exc}")
        if shell_cmd and not syntax_cache.get(command, False):
            continue
        checked += check_executable(
            command,
            label=label,
            shell_cmd=shell_cmd,
            config_dir=config_dir,
            home=home,
            seen=seen,
        )
    emit(OK, f"atalhos/startup verificados: {checked} comando(s)/script(s)")


SMOKE_TESTS = (
    "scripts/convert.sh",
    "scripts/images_convert.sh",
    "scripts/video_frames_extract.sh",
    "scripts/random-wallpaper.sh",
    "scripts/record.sh",
    "scripts/color_picker.sh",
    "scripts/idle_inhibit.sh",
)

CRITICAL_TOOLS = (
    ("niri", ["--version"]),
    ("waybar", ["--version"]),
    ("rofi", ["-version"]),
    ("swaybg", ["--version"]),
    ("swaylock", ["--version"]),
    ("jq", ["--version"]),
)


def validate_scripts(config_dir: Path) -> None:
    script_files: list[Path] = []
    for sub in (config_dir / "scripts", config_dir / "niri" / "scripts"):
        if sub.is_dir():
            script_files.extend(sorted(sub.rglob("*.sh")))
    if not script_files:
        emit(ERROR, f"nenhum script shell encontrado em {config_dir}/scripts")
        return
    bad = 0
    for script in script_files:
        try:
            first = script.read_text(encoding="utf-8", errors="replace").splitlines()[0]
        except (OSError, IndexError):
            first = "#!/usr/bin/env bash"
        if "/sh" in first and "bash" not in first:
            shell = shutil.which("sh") or "sh"
        else:
            shell = shutil.which("bash") or "bash"
        try:
            proc = subprocess.run(
                [shell, "-n", str(script)],
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                timeout=10,
            )
        except (OSError, subprocess.TimeoutExpired) as exc:
            emit(ERROR, f"falha ao checar sintaxe de {script}: {exc}")
            bad += 1
            continue
        if proc.returncode != 0:
            detail = (proc.stderr or proc.stdout or "").strip().splitlines()
            suffix = f" ({detail[0]})" if detail else ""
            emit(ERROR, f"script com erro de sintaxe: {script}{suffix}")
            bad += 1
    if bad == 0:
        emit(OK, f"scripts shell com sintaxe válida: {len(script_files)} arquivo(s)")

    smoke_fail = 0
    smoke_total = 0
    for rel in SMOKE_TESTS:
        script = config_dir / rel
        if not script.is_file():
            emit(ERROR, f"script esperado ausente: {script}")
            smoke_fail += 1
            continue
        smoke_total += 1
        with tempfile.TemporaryDirectory() as home_tmp:
            env = os.environ.copy()
            env["HOME"] = home_tmp
            env["XDG_CONFIG_HOME"] = os.path.join(home_tmp, ".config")
            env["XDG_CACHE_HOME"] = os.path.join(home_tmp, ".cache")
            env["XDG_STATE_HOME"] = os.path.join(home_tmp, ".local", "state")
            try:
                proc = subprocess.run(
                    [str(script), "--help"],
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    text=True,
                    timeout=10,
                    env=env,
                    cwd=home_tmp,
                )
                if proc.returncode != 0:
                    emit(ERROR, f"smoke test falhou: {rel} --help (rc={proc.returncode})")
                    smoke_fail += 1
            except (OSError, subprocess.TimeoutExpired) as exc:
                emit(ERROR, f"smoke test falhou: {rel} --help ({exc})")
                smoke_fail += 1
    if smoke_total and smoke_fail == 0:
        emit(OK, f"smoke tests (--help) passaram: {smoke_total} script(s)")

    tools_ok = 0
    for tool, args in CRITICAL_TOOLS:
        if not shutil.which(tool):
            continue
        try:
            proc = subprocess.run(
                [tool, *args],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.PIPE,
                text=True,
                timeout=10,
            )
            if proc.returncode != 0:
                detail = (proc.stderr or "").strip().splitlines()
                suffix = f" ({detail[0]})" if detail else ""
                emit(ERROR, f"comando crítico falhou: {tool} {' '.join(args)}{suffix}")
            else:
                tools_ok += 1
        except (OSError, subprocess.TimeoutExpired) as exc:
            emit(ERROR, f"comando crítico falhou: {tool} {' '.join(args)} ({exc})")
    if tools_ok:
        emit(OK, f"comandos críticos executados com sucesso: {tools_ok}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config-dir", required=True)
    parser.add_argument("--etc-dir", required=True)
    parser.add_argument("--home", required=True)
    args = parser.parse_args()
    config_dir = Path(args.config_dir).resolve()
    etc_dir = Path(args.etc_dir).resolve()
    home = Path(args.home).resolve()

    validate_niri(config_dir, home)
    validate_waybar(config_dir)
    validate_rofi(config_dir, home)
    validate_greetd(etc_dir)
    validate_portals(config_dir, etc_dir, home)
    validate_autostart(config_dir)
    validate_scripts(config_dir)
    return 1 if _ERRORS else 0


if __name__ == "__main__":
    sys.exit(main())
