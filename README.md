# void-niri

Setup pessoal de **Void Linux + Niri** (Wayland) — dotfiles e scripts para reproduzir o ambiente.

## O que tem aqui

- `.config/niri/` — config do compositor Niri (`config.kdl`) e scripts específicos (`scripts/`: atalhos, menu de saída, screenshot, scratchpad).
- `.config/scripts/` — scripts de utilidade da sessão (wallpaper/tema, lock/idle, screenshot/gravação, áudio/brilho/clipboard etc.). Veja `.config/scripts/README.md`.
- `.config/scripts/colors/` — geradores de tema por app a partir da paleta do pywal (chamados pelo `run-scripts.sh`).
- `.config/waybar/`, `rofi/`, `mako/`, `swaylock/`, `swayidle/`, `kitty/`, `cava/`, `fastfetch/`, `zathura/`, `mpv/` — configs dos aplicativos.
- `.config/xdg-desktop-portal-wlr/`, `autostart/`, `gtk-3.0/`, `gtk-4.0/`, `qt6ct/`, `nwg-look/` — portal/integração de desktop e aparência (GTK/Qt).
- `.config/mimeapps.list`, `.config/user-dirs.*` — apps padrão e diretórios do usuário.
- `.config/wallpapers/` — wallpapers versionados (padrão).
- `defaults/` — temas/cores fallback semeados pelo deploy quando não há paleta gerada.
- `etc/` — configs de sistema de referência (greetd, portals do Niri).
- `deploy.sh` — sincroniza repo <-> `~/.config` (com backup).
- `setup-root-void.sh` / `setup-void.sh` / `install.sh` / `bootstrap.sh` — instalação e ajustes de sistema (Void/runit, greetd, D-Bus, pacotes).
- `check.sh` — valida sintaxe dos scripts e dependências.
- `void_install_pkgs.txt` / `void_install_guide.md` — pacotes e guia de instalação (XBPS).

## Instalação rápida

```sh
# 1) Pacotes (ajuste conforme necessário)
sudo xbps-install -S git rsync niri xwayland-satellite Waybar rofi mako swaylock swayidle swaybg \
  grim slurp satty wl-clipboard cliphist wlsunset brightnessctl playerctl gpu-screen-recorder \
  xdg-desktop-portal xdg-desktop-portal-gnome xdg-desktop-portal-gtk pipewire wireplumber \
  polkit-kde-agent dbus elogind greetd tuigreet NetworkManager foot kitty thunar

# 2) Deploy dos dotfiles para ~/.config
./deploy.sh

# 3) Ajustes de sistema (root): sessão niri + D-Bus + serviços runit
sudo ./setup-root-void.sh
```

Depois faça logoff e entre na sessão **Niri** pelo greetd.

## Deploy (sincronização)

```sh
./deploy.sh            # repo -> ~/.config (faz backup do que substituir)
./deploy.sh --pull     # ~/.config -> repo (para commitar mudanças locais)
./deploy.sh --generate # regenera cores do tema a partir do wallpaper atual
./deploy.sh --dry-run  # mostra o que seria feito
```

Backups ficam em `~/.cache/void-niri/backups/<timestamp>/`.

## Notas (Niri)

- Config principal: `~/.config/niri/config.kdl` (hot-reload ao salvar).
- Scripts exclusivos do Niri: `~/.config/niri/scripts/` (screenshot adaptado ao `niri msg`, menu de saída, listagem de atalhos, scratchpad simples).
- Scratchpad: `Alt+Z` usa `~/.config/niri/scripts/scratchpad.sh` (niri não tem scratchpad nativo; dá para trocar por `niri-scratchpad`).
- Screencast/portal: prefira `xdg-desktop-portal-gnome` na sessão Niri (`etc/xdg/xdg-desktop-portal/niri-portals.conf` como referência).
- A Waybar usa módulos `niri/workspaces` e `niri/window`.

## Estrutura

```
.
├── .config/                # dotfiles (copiados para ~/.config)
│   ├── niri/               # compositor (config.kdl + scripts/)
│   ├── scripts/            # scripts compartilhados
│   ├── waybar/ rofi/ mako/ swaylock/ swayidle/ kitty/ ...
│   └── wallpapers/
├── etc/                    # configs de sistema (referência)
├── deploy.sh
├── setup-root-void.sh
└── void_install_pkgs.txt
```

## Licença

MIT (veja `LICENSE`).
