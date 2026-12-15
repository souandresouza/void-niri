#!/usr/bin/env python3
"""Detecta o teclado externo pelo HID e, opcionalmente, lê as teclas visíveis em fotos.

Uso:
    detect-keyboard.py                 # hardware + fotos padrão
    detect-keyboard.py --no-ocr        # só hardware
    detect-keyboard.py foto1.jpg ...   # usa essas fotos para OCR
"""

from __future__ import annotations

import glob
import os
import re
import subprocess
import sys
import tempfile
from collections import Counter
from pathlib import Path

USAGE_NAMES = {
    0x04: "a", 0x05: "b", 0x06: "c", 0x07: "d", 0x08: "e", 0x09: "f",
    0x0A: "g", 0x0B: "h", 0x0C: "i", 0x0D: "j", 0x0E: "k", 0x0F: "l",
    0x10: "m", 0x11: "n", 0x12: "o", 0x13: "p", 0x14: "q", 0x15: "r",
    0x16: "s", 0x17: "t", 0x18: "u", 0x19: "v", 0x1A: "w", 0x1B: "x",
    0x1C: "y", 0x1D: "z",
    0x1E: "1", 0x1F: "2", 0x20: "3", 0x21: "4", 0x22: "5", 0x23: "6",
    0x24: "7", 0x25: "8", 0x26: "9", 0x27: "0",
    0x28: "Enter", 0x29: "Esc", 0x2A: "Backspace", 0x2B: "Tab",
    0x2C: "Space", 0x2D: "-", 0x2E: "=", 0x2F: "[", 0x30: "]",
    0x31: "\\", 0x32: "#", 0x33: ";", 0x34: "'", 0x35: "`",
    0x36: ",", 0x37: ".", 0x38: "/", 0x39: "CapsLock",
    0x3A: "F1", 0x3B: "F2", 0x3C: "F3", 0x3D: "F4", 0x3E: "F5",
    0x3F: "F6", 0x40: "F7", 0x41: "F8", 0x42: "F9", 0x43: "F10",
    0x44: "F11", 0x45: "F12",
    0x46: "PrtSc", 0x47: "ScrollLock", 0x48: "Pause", 0x49: "Insert",
    0x4A: "Home", 0x4B: "PgUp", 0x4C: "Delete", 0x4D: "End",
    0x4E: "PgDn", 0x4F: "Right", 0x50: "Left", 0x51: "Down", 0x52: "Up",
    0x53: "NumLock", 0x54: "Kp/", 0x55: "Kp*", 0x56: "Kp-", 0x57: "Kp+",
    0x58: "KpEnter", 0x59: "Kp1", 0x5A: "Kp2", 0x5B: "Kp3", 0x5C: "Kp4",
    0x5D: "Kp5", 0x5E: "Kp6", 0x5F: "Kp7", 0x60: "Kp8", 0x61: "Kp9",
    0x62: "Kp0", 0x63: "Kp.", 0x64: "NonUsBackslash", 0x65: "Compose",
    0x66: "Power", 0x67: "Kp=", 0xE0: "LCtrl", 0xE1: "LShift",
    0xE2: "LAlt", 0xE3: "LWin", 0xE4: "RCtrl", 0xE5: "RShift",
    0xE6: "RAlt/AltGr", 0xE7: "RWin",
}

CONSUMER_NAMES = {
    0x00: "Power", 0x01: "VolumeUp", 0x02: "VolumeDown", 0x03: "Mute",
    0x04: "Play/Pause", 0x05: "Stop", 0x06: "Previous", 0x07: "Next",
    0x08: "Eject", 0x09: "Volume", 0x0A: "Mail", 0x0B: "Calculator",
    0x0C: "LocalMachine", 0x221: "Search", 0x223: "GoHome",
    0x22A: "Back", 0x22B: "Forward", 0x22D: "Refresh",
    0x2A0: "BrightnessUp", 0x2A1: "BrightnessDown",
    0x2C3: "RGB/Toggle", 0x2C4: "RGB/Hue", 0x2C5: "RGB/Saturation",
    0x2C7: "RGB/Effect", 0x2C8: "RGB/Speed", 0x2C9: "RGB/Brightness",
}

KEY_RE = re.compile(
    r"\b(F1[0-2]|F[1-9]|Esc|Enter|Backspace|Tab|Caps\s*Lock|CapsLk|"
    r"Shift|Ctrl|Win|AltGr|Alt|Space|Home|End|PgUp|PgDn|Pgup|Pgdn|"
    r"Insert|Ins|Delete|Del|PrtSc|Print|Num\s*Lock|Scroll|Pause|"
    r"alexa|FnLock|Fn|Up|Down|Left|Right)\b", re.I
)


def summarize(keys, cons):
    groups = [
        ("letras a-z", {chr(c) for c in range(ord('a'), ord('z') + 1)}),
        ("números 0-9", {str(n) for n in range(10)}),
        ("F1-F12", {f"F{n}" for n in range(1, 13)}),
        ("teclado numérico", {k for k in keys if k.startswith("Kp")} | {"NumLock", "Power"}),
        ("setas", {"Up", "Down", "Left", "Right"}),
        ("navegação", {"Home", "End", "PgUp", "PgDn", "Insert", "Delete",
                       "PrtSc", "ScrollLock", "Pause"}),
        ("modificadores", {"LCtrl", "RCtrl", "LShift", "RShift", "LAlt",
                           "RAlt/AltGr", "LWin", "RWin"}),
        ("básicas", {"Esc", "Tab", "CapsLock", "Space", "Enter", "Backspace",
                     "Compose"}),
    ]
    keyset = set(keys)
    labels = [name for name, members in groups if members & keyset]
    extras = keyset - set().union(*(m for _, m in groups))
    if extras:
        labels.append("outros: " + ", ".join(sorted(extras)))
    if cons:
        labels.append("mídia/RGB: " + ", ".join(cons))
    return ", ".join(labels)


def usb_names():
    names = {}
    for dev in sorted(glob.glob("/sys/bus/usb/devices/*")):
        try:
            vendor = Path(dev, "idVendor").read_text().strip().lower()
            product = Path(dev, "idProduct").read_text().strip().lower()
            name = Path(dev, "product").read_text().strip()
            maker = Path(dev, "manufacturer").read_text().strip()
        except OSError:
            continue
        names[(vendor, product)] = f"{maker} {name}".strip()
    return names


def detect_hardware():
    print("== Hardware ==")
    found = False
    names = usb_names()
    devices: dict[tuple[str, str], tuple[set[str], set[str]]] = {}
    for dev in sorted(glob.glob("/sys/bus/hid/devices/*")):
        try:
            vendor = Path(dev, "id", "vendor").read_text().strip().lower()
            product = Path(dev, "id", "product").read_text().strip().lower()
            data = Path(dev, "report_descriptor").read_bytes()
        except OSError:
            continue
        usages = parse_descriptor(data)
        if not usages.get(0x07):
            continue
        keys, cons = devices.setdefault((vendor, product), (set(), set()))
        keys.update(USAGE_NAMES[u] for u in usages[0x07] if u in USAGE_NAMES)
        cons.update(CONSUMER_NAMES[u] for u in usages.get(0x0C, set())
                    if u in CONSUMER_NAMES)
    for (vendor, product), (keys, cons) in devices.items():
        found = True
        print(f"  {vendor}:{product}  {names.get((vendor, product), 'HID keyboard')}")
        if keys or cons:
            print(f"    HID: {summarize(sorted(keys), sorted(cons))}")
    if not found:
        print("  Nenhum teclado HID encontrado.")


def parse_descriptor(data):
    """Parser mínimo de HID: devolve {usage_page: set(usages)}."""
    usages: dict[int, set[int]] = {}
    page = 0x01
    minimum = maximum = None
    i = 0
    while i < len(data):
        item = data[i]
        size = item & 0x03
        if size == 3:
            size = 4
        tag = (item >> 4) & 0x0F
        kind = item & 0xFC
        value = int.from_bytes(data[i+1:i+1+size], "little", signed=False) if size else 0
        i += 1 + size
        if kind == 0x04:            # Usage Page (global)
            page = value
        elif kind == 0x08:          # Usage (local)
            usages.setdefault(page, set()).add(value & 0xFFFF)
        elif kind == 0x18:          # Usage Minimum
            minimum = value
        elif kind == 0x28:          # Usage Maximum
            maximum = value
            if minimum is not None and maximum >= minimum:
                usages.setdefault(page, set()).update(range(minimum, maximum + 1))
            minimum = maximum = None
        elif tag == 0x0A and kind == 0xA0:  # Collection: limpa locais
            minimum = maximum = None
        elif tag == 0x0C and kind == 0xC0:  # End Collection
            minimum = maximum = None
    return usages


def norm(label: str) -> str:
    label = re.sub(r"\s+", "", label.strip().lower())
    if label.startswith("pg"):
        label = "pg" + label[2:]
    return {"capslock": "capslock", "prtsc": "prtsc", "print": "prtsc",
            "insert": "ins", "delete": "del", "space": "space"}.get(label, label)


def run(cmd):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=45).stdout
    except (OSError, subprocess.TimeoutExpired):
        return ""


def ocr_photos(photos):
    print("\n== OCR das fotos ==")
    found = Counter()
    for photo in photos:
        print(f"  {photo}")
        for threshold in (55, 65, 75):
            tmp = os.path.join(
                tempfile.gettempdir(),
                f"kbd_{os.path.basename(photo)}_{threshold}.png")
            run(["magick", photo, "-colorspace", "Gray", "-resize", "200%",
                 "-unsharp", "0x1", "-threshold", f"{threshold}%", tmp])
            for psm in (6, 11):
                text = run(["tesseract", tmp, "stdout", "-l", "eng+por",
                            "--psm", str(psm)])
                for match in KEY_RE.finditer(text):
                    found[norm(match.group(1))] += 1
            if os.path.exists(tmp):
                os.remove(tmp)
        if found:
            print("    teclas reconhecidas até agora: " +
                  ", ".join(sorted(found, key=lambda k: (-found[k], k))))
    if not found:
        print("  Nenhuma tecla reconhecida (foto muito inclinada/escura).")
    return found


def main():
    args = sys.argv[1:]
    no_ocr = "--no-ocr" in args
    photos = [a for a in args if a != "--no-ocr"]
    if not photos and not no_ocr:
        photos = sorted(glob.glob(os.path.expanduser(
            "~/Downloads/Telegram Desktop/*.jpg")))
    detect_hardware()
    if no_ocr:
        return
    ocr_photos(photos)


if __name__ == "__main__":
    main()
