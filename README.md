# void-niri

Setup pessoal de **Void Linux + Niri** (Wayland) — dotfiles e scripts para reproduzir o ambiente.

![Screenshot do ambiente Niri + Waybar](screenshots/niri-waybar.png)

## O que tem aqui

- `.config/niri/` — config do compositor Niri (`config.kdl`) e scripts específicos (`scripts/`: atalhos, menu de saída, screenshot, scratchpad).
- `.config/scripts/` — scripts de utilidade da sessão (wallpaper/tema, lock/idle, screenshot/gravação, áudio/brilho/clipboard etc.). Veja `.config/scripts/README.md`.
- `.config/scripts/colors/` — geradores de tema por app a partir da paleta do pywal (chamados pelo `run-scripts.sh`).
- `.config/waybar/`, `rofi/`, `mako/`, `swaylock/`, `swayidle/`, `kitty/`, `cava/`, `fastfetch/`, `zathura/`, `mpv/` — configs dos aplicativos.
- `.config/xdg-desktop-portal-wlr/`, `autostart/`, `gtk-3.0/`, `gtk-4.0/`, `qt6ct/`, `nwg-look/` — portal/integração de desktop e aparência (GTK/Qt).
- `.config/mimeapps.list`, `.config/user-dirs.*` — apps padrão e diretórios do usuário.
- `.config/wallpapers/` — wallpapers versionados (padrão).
- `defaults/` — temas/cores fallback semeados pelo deploy quando não há paleta gerada (inclui mako/waybar/rofi/kitty/swaylock/zathura/cava).
- `etc/` — configs de sistema de referência (greetd, portals do Niri).
- `deploy.sh` — sincroniza repo <-> `~/.config` (com backup, `--dry-run`, `--prune` e `--rollback ID`).
- `shortcuts.sh` — gera/verifica a seção de atalhos do `README.md` a partir de `.config/niri/config.kdl` (`--write`, `--check`, `--print`).
- `setup-root-void.sh` — ajustes de sistema (root): greetd/tuigreet, D-Bus da sessão, serviços runit. (`setup-void.sh` é alias de compatibilidade; não ativa autologin por padrão).
- `install.sh` / `bootstrap.sh` — orquestradores de instalação (veja nota de segurança abaixo). `install.sh` valida o manifesto de pacotes, faz pré-voo de hardware somente leitura, instala só os ausentes, roda o deploy como usuário e aplica ajustes como root (`--all`; há `--dry-run`, `--check-manifest` e `--detect-hardware`).
- `detect-hardware.sh` — pré-voo somente leitura (GPU/firmware/notebook/saídas) que compara sugestões com o manifesto e nunca instala pacotes.
- `check.sh` — valida sintaxe dos scripts, ShellCheck, shfmt, dependências, manifesto e documentação/configurações.
- `doctor.sh` / `validate-configs.sh` — diagnosticam o ambiente e validam configs (Niri, Waybar JSONC/CSS, Rofi, greetd TOML, portais, autostart, scripts e smoke tests), além de atalhos/startups do `config.kdl`, divergências repo x instalado e as cinco camadas gráficas (driver instalado, módulo do kernel, renderizador, sessão Wayland e Niri com aceleração).
- `lib/validate-configs.py` — biblioteca Python usada por `validate-configs.sh` e `doctor.sh`; `lib/doctor-hardware.sh` implementa as camadas gráficas do `doctor.sh`.
- `docs/hardware.md` — guia de hardware, camadas do diagnóstico e matriz de compatibilidade testada (AMD como referência; Intel/NVIDIA ainda não validadas em hardware real; notebooks, múltiplos monitores, HiDPI, suspensão/retomada).
- `docs/troubleshooting.md` — problemas comuns e diagnóstico rápido.
- `void_install_pkgs.txt` / `void_install_guide.md` — pacotes e guia de instalação (XBPS).

## Instalação rápida

> **Segurança:** `bootstrap.sh`/`install.sh` executam ajustes como **root**. Revise os scripts antes de rodar como root. Para clonar sem executar nada automaticamente: `sh bootstrap.sh --clone-only`.

```sh
# 0) (opção segura) clonar e revisar antes de executar qualquer script como root
# sh bootstrap.sh --clone-only
# less ~/void-niri/install.sh ~/void-niri/setup-root-void.sh

# 1) Pacotes (ajuste conforme necessário; lista completa em void_install_pkgs.txt)
sudo xbps-install -S git rsync niri xwayland-satellite Waybar rofi mako swaylock swayidle swaybg \
  grim slurp satty wl-clipboard cliphist wlsunset brightnessctl playerctl gpu-screen-recorder \
  xdg-desktop-portal xdg-desktop-portal-gnome xdg-desktop-portal-gtk pipewire wireplumber \
  polkit-kde-agent dbus elogind greetd tuigreet NetworkManager foot kitty thunar

# 2) Deploy dos dotfiles para ~/.config
./deploy.sh

# 3) Ajustes de sistema (root): greetd/tuigreet + sessão niri (D-Bus) + portal + serviços runit
#    Opcional: passe seu usuário (personaliza autologin apenas se ele estiver configurado).
sudo ./setup-root-void.sh "$USER"
```

Alternativa (orquestrador, após revisar):

```sh
sh ./install.sh --check-manifest         # valida void_install_pkgs.txt (sem root)
sh ./install.sh --detect-hardware        # pré-voo de GPU/firmware/notebook (sem root)
sudo sh ./install.sh --dry-run --all "$USER"  # mostra o que será feito (inclui pré-voo)
sudo sh ./install.sh --all "$USER"       # pacotes ausentes + deploy como usuário + sistema
```

O `install.sh` é idempotente: pacotes já instalados são ignorados e o deploy
sem mudanças não reescreve arquivos nem cria backups. Antes de instalar (e
também no `--dry-run`), ele executa `detect-hardware.sh` em modo somente
leitura, sugere pacotes de driver/firmware conforme a GPU/notebook e compara
com o manifesto do perfil; **nenhum pacote extra é instalado sem confirmação**
(instale manualmente os sugeridos ou adicione-os ao manifesto/perfil). O
`setup-root-void.sh` é transacional — em caso de erro no meio, restaura
arquivos alterados, remove os criados na execução e reverte permissões
(ex.: `/tmp`), mantendo o backup em `/var/backups/void-niri/setup-*`.

### Perfis

```sh
sh ./install.sh --list-profiles
sudo sh ./install.sh --profile minimal        # só o essencial da sessão Niri
sudo sh ./install.sh --profile desktop        # lista completa (void_install_pkgs.txt)
sudo sh ./install.sh --profile development    # desktop + extras de dev
```

Cada perfil em `profiles/<nome>/` pode ter `packages.txt` (substitui a lista
base), `extra-packages.txt` (soma à base) e `components.txt` (`pkgs`, `deploy`,
`system`). Detalhes em [`profiles/README.md`](profiles/README.md).

Depois faça logoff e entre na sessão **Niri** pelo greetd.

## Requisitos e compatibilidade

- Void Linux (glibc) com runit; xbps para pacotes.
- Sessão Wayland via Niri (greetd/tuigreet opcional — pode iniciar pelo tty com `dbus-run-session -- niri --session`).
- Placa de vídeo com driver Mesa/Vulkan/OpenGL funcional; a config do Niri não fixa nomes de saída, então funciona em qualquer layout de monitores (um ou vários).
- Gerenciador de rede: NetworkManager; áudio: PipeWire (+ pipewire-pulse) com `pulseaudio-utils`.
- Atalhos e apps padrão assumem os pacotes de `void_install_pkgs.txt`; ausências podem ser verificadas com `./doctor.sh`.
- Detalhes por GPU (AMD/Intel/NVIDIA), camadas gráficas do `doctor.sh`, matriz de compatibilidade testada (AMD como referência; NVIDIA não validada em hardware real), múltiplos monitores, HiDPI e suspensão/retomada: [`docs/hardware.md`](docs/hardware.md). Use `sh ./install.sh --detect-hardware` para um pré-voo somente leitura do hardware atual.
- Problemas comuns: veja [`docs/troubleshooting.md`](docs/troubleshooting.md).

## Atalhos (Niri)

<!-- shortcuts:start -->
_Gerado automaticamente por `./shortcuts.sh` a partir de `.config/niri/config.kdl`. Não edite esta seção manualmente._

`Mod` equivale a `Super` na configuração padrão do Niri. Lista completa de atalhos: `Super+Shift+Slash` (`show-hotkey-overlay`) ou `Super+A`.

### Geral

| Atalho | Ação |
| --- | --- |
| `Mod+Shift+Slash` | `show-hotkey-overlay` |

### Apps / lançadores

| Atalho | Ação |
| --- | --- |
| `Super+Space` | **Launcher: rofi** — `spawn "rofi" "-show" "drun"` |
| `Super+Return` | **Terminal: kitty** — `spawn "kitty"` |
| `Super+E` | **Arquivos: thunar** — `spawn "thunar"` |
| `Super+B` | `spawn "firefox"` |
| `Super+T` | `spawn "Telegram"` |
| `Super+D` | `spawn "blueman-manager"` |
| `Super+Y` | `spawn "kitty" "--app-id" "yazi" "-e" "yazi"` |
| `Super+W` | `spawn "kitty" "--app-id" "btop" "-e" "btop"` |
| `Super+N` | `spawn "kitty" "--app-id" "nmtui" "-e" "nmtui"` |
| `Super+S` | `spawn "kitty" "--app-id" "tty-clock" "-e" "tty-clock" "-s" "-c" "-D"` |
| `Super+U` | `spawn "rofi" "-show" "emoji" "-emoji-mode" "insert"` |
| `Super+A` | **Atalhos (niri)** — `spawn-sh "~/.config/niri/scripts/niri-keys.sh"` |
| `Super+L` | **Bloquear tela** — `spawn-sh "~/.config/scripts/lock.sh"` |
| `Super+P` | `spawn-sh "~/.config/scripts/refresh-waybar.sh"` |
| `Super+H` | `spawn-sh "~/.config/scripts/random-wallpaper.sh"` |
| `Super+I` | `spawn-sh "~/.config/scripts/images_convert.sh"` |
| `Super+J` | `spawn-sh "~/.config/scripts/video_frames_extract.sh"` |
| `Super+K` | `spawn-sh "~/.config/scripts/dnd-toggle.sh"` |
| `Super+Shift+G` | `spawn-sh "~/.config/scripts/record.sh --gpu"` |
| `Super+X` | `spawn-sh "~/.config/scripts/android_mirror.sh"` |
| `Super+C` | `spawn-sh "~/.config/scripts/color_picker.sh -hex"` |
| `Super+V` | `spawn-sh "~/.config/scripts/clipboard_toggle.sh"` |
| `Super+Shift+O` | `spawn-sh "~/.config/scripts/osk.sh"` |

### Screenshots (scripts próprios; modo window adaptado para niri)

| Atalho | Ação |
| --- | --- |
| `Print` | `spawn-sh "~/.config/niri/scripts/screenshot.sh all"` |
| `Alt+Print` | `spawn-sh "~/.config/niri/scripts/screenshot.sh monitor"` |
| `Ctrl+Print` | `spawn-sh "~/.config/niri/scripts/screenshot.sh region"` |
| `Shift+Print` | `spawn-sh "~/.config/niri/scripts/screenshot.sh annotate"` |
| `Ctrl+Shift+Print` | `spawn-sh "~/.config/niri/scripts/screenshot.sh window"` |
| `Super+Print` | `spawn-sh "~/.config/niri/scripts/screenshot.sh ocr"` |

### Sessão / janelas

| Atalho | Ação |
| --- | --- |
| `Super+Q` | `close-window` |
| `Super+M` | `spawn-sh "~/.config/niri/scripts/exit.sh"` |
| `Super+Shift+Q` | `quit` |

### Foco

| Atalho | Ação |
| --- | --- |
| `Alt+Left` | `focus-column-left` |
| `Alt+Right` | `focus-column-right` |
| `Alt+Up` | `focus-window-up` |
| `Alt+Down` | `focus-window-down` |
| `Shift+Ctrl+Tab` | `focus-window-down-or-column-right` |

### Mover janelas/colunas

| Atalho | Ação |
| --- | --- |
| `Ctrl+Alt+Up` | `move-window-up` |
| `Ctrl+Alt+Down` | `move-window-down` |
| `Ctrl+Alt+Left` | `move-column-left` |
| `Ctrl+Alt+Right` | `move-column-right` |

### Estado da janela

| Atalho | Ação |
| --- | --- |
| `Alt+Tab` | `toggle-overview` |
| `Alt+Backslash` | `toggle-window-floating` |
| `Alt+A` | `maximize-column` |
| `Super+F` | `fullscreen-window` |
| `Super+Shift+F` | `maximize-window-to-edges` |
| `Alt+Z` | `spawn-sh "~/.config/niri/scripts/scratchpad.sh toggle"` |

### Colunas/largura

| Atalho | Ação |
| --- | --- |
| `Alt+E` | `set-column-width "100%"` |
| `Alt+X` | `switch-preset-column-width` |
| `Alt+Super+Ctrl+Left` | `consume-or-expel-window-left` |
| `Alt+Super+Ctrl+Right` | `consume-or-expel-window-right` |
| `Alt+Super+Ctrl+Up` | `consume-window-into-column` |
| `Alt+Super+Ctrl+Down` | `expel-window-from-column` |

### Workspaces

| Atalho | Ação |
| --- | --- |
| `Super+Left` | `focus-workspace-up` |
| `Super+Right` | `focus-workspace-down` |
| `Ctrl+Left` | `focus-workspace-up` |
| `Ctrl+Right` | `focus-workspace-down` |
| `Ctrl+Super+Left` | `move-column-to-workspace-up` |
| `Ctrl+Super+Right` | `move-column-to-workspace-down` |
| `Alt+1` | `focus-workspace 1` |
| `Alt+2` | `focus-workspace 2` |
| `Alt+3` | `focus-workspace 3` |
| `Alt+4` | `focus-workspace 4` |
| `Alt+5` | `focus-workspace 5` |
| `Alt+6` | `focus-workspace 6` |
| `Alt+7` | `focus-workspace 7` |
| `Alt+8` | `focus-workspace 8` |
| `Alt+9` | `focus-workspace 9` |
| `Super+1` | `move-column-to-workspace 1` |
| `Super+2` | `move-column-to-workspace 2` |
| `Super+3` | `move-column-to-workspace 3` |
| `Super+4` | `move-column-to-workspace 4` |
| `Super+5` | `move-column-to-workspace 5` |
| `Super+6` | `move-column-to-workspace 6` |
| `Super+7` | `move-column-to-workspace 7` |
| `Super+8` | `move-column-to-workspace 8` |
| `Super+9` | `move-column-to-workspace 9` |

### Monitores

| Atalho | Ação |
| --- | --- |
| `Alt+Shift+Left` | `focus-monitor-left` |
| `Alt+Shift+Right` | `focus-monitor-right` |
| `Super+Alt+Left` | `move-column-to-monitor-left` |
| `Super+Alt+Right` | `move-column-to-monitor-right` |

### Redimensionar

| Atalho | Ação |
| --- | --- |
| `Shift+Up` | `set-window-height "-50"` |
| `Shift+Down` | `set-window-height "+50"` |
| `Shift+Left` | `set-column-width "-50"` |
| `Shift+Right` | `set-column-width "+50"` |

### Mídia / brilho (mesmos comandos)

| Atalho | Ação |
| --- | --- |
| `Shift+XF86MonBrightnessUp` | `spawn-sh "~/.config/scripts/brightness.sh max"` |
| `XF86MonBrightnessUp` | `spawn-sh "~/.config/scripts/brightness.sh up"` |
| `XF86MonBrightnessDown` | `spawn-sh "~/.config/scripts/brightness.sh down"` |
| `XF86AudioRaiseVolume` | `spawn-sh "wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+"` |
| `XF86AudioLowerVolume` | `spawn-sh "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"` |
| `XF86AudioMute` | `spawn-sh "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"` |
| `XF86AudioMicMute` | `spawn-sh "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"` |
| `XF86AudioNext` | `spawn-sh "playerctl next"` |
| `XF86AudioPrev` | `spawn-sh "playerctl previous"` |
| `XF86AudioPlay` | `spawn-sh "playerctl play-pause"` |
<!-- shortcuts:end -->

Fonte de verdade: `~/.config/niri/config.kdl` (hot-reload ao salvar). A seção
acima é gerada por `./shortcuts.sh --write` e verificada por
`./shortcuts.sh --check` (também no `./check.sh --docs` e no CI); não edite a
lista manualmente.

### Sobre o `tuigreet`

O `setup-root-void.sh` configura o greetd para usar o `tuigreet`, mas **não baixa binário da internet**. Instale pelo pacote do Void (`greetd` + `tuigreet`, recomendado) ou forneça manualmente um binário verificado em `./bin/tuigreet` antes de rodar o setup. Releases oficiais: https://github.com/apognu/tuigreet/releases
## Deploy (sincronização)

```sh
./deploy.sh            # repo -> ~/.config (faz backup do que substituir)
./deploy.sh --pull     # ~/.config -> repo (para commitar mudanças locais)
./deploy.sh --generate # regenera cores do tema a partir do wallpaper atual
./deploy.sh --dry-run  # mostra o que seria feito
./deploy.sh --prune    # também remove em ~/.config arquivos que saíram do repo
```

Backups ficam em `~/.cache/void-niri/backups/<timestamp>-<pid>/`, com
`manifest.tsv` registrando arquivos/diretórios criados para permitir rollback
integral da execução.

> **Nota sobre `--prune`:** remove do destino arquivos que não existem mais no repo (exceto `wallpapers`, que nunca é podado). O deploy usa `rsync --backup`, então arquivos substituídos (e também os removidos pelo `--prune`) ficam guardados no backup da execução — ainda assim use `--dry-run` antes para revisar.

### Recuperar backup / rollback

```sh
# listar backups
ls -la ~/.cache/void-niri/backups/

# prévia do que será restaurado/removido (não altera nada)
./deploy.sh --rollback <timestamp-pid> --dry-run

# restaurar de verdade (pede confirmação; --yes evita o prompt)
./deploy.sh --rollback <timestamp-pid> --yes
```

O rollback valida o ID e o backup, restaura os arquivos substituídos/removidos
daquela execução e remove os arquivos/diretórios que foram criados por ela.
Arquivos não gerenciados (ex.: extras em `~/.config/niri`) são preservados;
backups antigos sem `manifest.tsv` restauram apenas os arquivos existentes no
backup.

## Notas (Niri)

- Config principal: `~/.config/niri/config.kdl` (hot-reload ao salvar).
- Scripts exclusivos do Niri: `~/.config/niri/scripts/` (screenshot adaptado ao `niri msg`, menu de saída, listagem de atalhos, scratchpad simples).
- Scratchpad: `Alt+Z` usa `~/.config/niri/scripts/scratchpad.sh` (niri não tem scratchpad nativo; dá para trocar por `niri-scratchpad`).
- Screencast/portal: prefira `xdg-desktop-portal-gnome` na sessão Niri. Referência em `etc/xdg/xdg-desktop-portal/niri-portals.conf` (o `setup-root-void.sh` instala em `/etc/xdg/xdg-desktop-portal/`).
- A Waybar usa módulos `niri/workspaces` e `niri/window`.

## Estrutura

```
.
├── .config/                # dotfiles (copiados para ~/.config)
│   ├── niri/               # compositor (config.kdl + scripts/)
│   ├── scripts/            # scripts compartilhados
│   ├── waybar/ rofi/ mako/ swaylock/ swayidle/ kitty/ ...
│   └── wallpapers/
├── docs/                   # hardware (GPU/monitores/HiDPI/suspensão) e troubleshooting
├── etc/                    # configs de sistema (referência)
├── lib/                    # biblioteca de validação de configs (Python + integração shell)
├── profiles/               # perfis de instalação (minimal, desktop, development)
├── tests/                  # testes automatizados (deploy, clean install, setup-root, install, detect-hardware, doctor, configs, shortcuts)
├── screenshots/            # capturas do ambiente
├── deploy.sh
├── setup-root-void.sh
├── install.sh
├── bootstrap.sh
├── detect-hardware.sh
├── shortcuts.sh
├── validate-configs.sh
├── check.sh
├── doctor.sh
└── void_install_pkgs.txt
```

## Verificação

```sh
./check.sh                  # sintaxe de todos os scripts .sh
./check.sh --shellcheck     # ShellCheck em todos os scripts (severidade warning)
./check.sh --shfmt          # verifica formatação (shfmt -d) de todos os scripts
./check.sh --deps           # dependências do ambiente (comandos instalados)
./check.sh --deps-manifest  # comandos obrigatórios x pacotes em void_install_pkgs.txt
./check.sh --docs           # atalhos do README sincronizados com config.kdl
./check.sh --configs        # valida configs (Waybar/Rofi/greetd/portais/scripts) e smoke tests
./check.sh --all            # tudo acima
```

Formatação: `shfmt -w` usa as opções de `.editorconfig` (4 espaços, `case` indentado).
Manifesto de dependências: `tests/deps-manifest.tsv` (comando → pacote XBPS → obrigatório/opcional).

Testes:

```sh
bash tests/test_deploy.sh         # --dry-run, --prune, backups e --rollback (push/pull)
bash tests/test_clean_install.sh  # instalação em HOME/XDG vazios + idempotência
bash tests/test_setup_root.sh     # rollback transacional + idempotência do setup-root
bash tests/test_install.sh        # manifesto, seletor de pacotes, dry-run e pré-voo de hardware (root opcional)
bash tests/test_detect_hardware.sh # detecção de GPU/notebook/saídas com /sys e /proc sintéticos
bash tests/test_doctor.sh         # diagnóstico em HOME/raiz simulados
bash tests/test_configs.sh        # validação de configs válidas/inválidas (Waybar/Rofi/greetd/portais/scripts)
bash tests/test_shortcuts.sh      # geração/verificação de atalhos do README
```

CI (`.github/workflows/ci.yml`), em push/PR:

- **lint** — sintaxe + ShellCheck (todos os scripts) + shfmt + manifest de dependências + docs/configs;
- **tests** — os oito testes acima em Ubuntu;
- **clean-install** — os mesmos testes dentro de um container Void Linux (`ghcr.io/void-linux/void-glibc-full`), incluindo os testes privilegiados do `install.sh`.

## Diagnóstico

```sh
./doctor.sh
```

Verifica comandos obrigatórios (`tests/deps-manifest.tsv`), config do Niri
(`niri validate` + estrutura + atalhos/startups), configs da Waybar
(JSONC/CSS), Rofi (`.rasi` e `rofi -dump-config` quando instalado), greetd
(TOML e `greetd --check-config` quando instalado), portais do Niri/wlr,
autostart, sintaxe dos scripts e smoke tests (`--help`), comandos críticos,
serviços runit habilitados/ativos, D-Bus de sessão, PipeWire, portal
configurado e divergências entre o repositório e os arquivos instalados.
Retorna `1` se houver erros (avisos não falham).

`./validate-configs.sh` executa a mesma validação de configs/scripts no
repositório; use `./validate-configs.sh --installed` para validar o ambiente
instalado (`~/.config` e `/etc`).


## Licença

MIT (veja `LICENSE`).
