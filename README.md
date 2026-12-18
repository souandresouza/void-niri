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
- `deploy.sh` — sincroniza repo <-> `~/.config` (com backup).
- `setup-root-void.sh` — ajustes de sistema (root): greetd/tuigreet, D-Bus da sessão, serviços runit. (`setup-void.sh` é alias de compatibilidade; não ativa autologin por padrão).
- `install.sh` / `bootstrap.sh` — orquestradores de instalação (veja nota de segurança abaixo). `install.sh` valida o manifesto de pacotes, instala só os ausentes, roda o deploy como usuário e aplica ajustes como root (`--all`; há `--dry-run` e `--check-manifest`).
- `check.sh` — valida sintaxe dos scripts, ShellCheck, shfmt e dependências.
- `doctor.sh` — diagnostica o ambiente (comandos, config Niri, serviços runit, D-Bus, PipeWire, portals, atalhos e divergências repo x instalado).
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
sudo sh ./install.sh --dry-run --all "$USER"  # mostra o que será feito
sudo sh ./install.sh --all "$USER"       # pacotes ausentes + deploy como usuário + sistema
```

O `install.sh` é idempotente: pacotes já instalados são ignorados e o deploy
sem mudanças não reescreve arquivos nem cria backups. O `setup-root-void.sh`
é transacional — em caso de erro no meio, restaura arquivos alterados, remove
os criados na execução e reverte permissões (ex.: `/tmp`), mantendo o backup em
`/var/backups/void-niri/setup-*`.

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
- Problemas comuns: veja [`docs/troubleshooting.md`](docs/troubleshooting.md).

## Atalhos principais (Niri)

- `Super+Return` — terminal (`kitty`)
- `Super+D` — launcher (`rofi`)
- `Super+B` — navegador (`firefox`)
- `Super+E` — arquivos (`thunar`)
- `Super+Q` — fechar janela
- `Super+F` — maximizar coluna / `Super+Shift+F` — fullscreen
- `Super+1..9` — workspaces
- `Alt+Z` — scratchpad (toggle)
- `Super+W` / `Super+Shift+W` — escolher wallpaper / aleatório (tema)
- `Print` / `Shift+Print` / `Ctrl+Print` — screenshot (região / tela / janela)
- `Super+Shift+E` — menu de saída
- `Super+Shift+?` — lista de atalhos

Fonte de verdade: `~/.config/niri/config.kdl` (carrega hot-reload ao salvar).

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

Backups ficam em `~/.cache/void-niri/backups/<timestamp>/`.

> **Nota sobre `--prune`:** remove do destino arquivos que não existem mais no repo (exceto `wallpapers`, que nunca é podado). O deploy usa `rsync --backup`, então arquivos substituídos (e também os removidos pelo `--prune`) ficam guardados no backup da execução — ainda assim use `--dry-run` antes para revisar.

### Recuperar backup

```sh
# listar backups
ls -la ~/.cache/void-niri/backups/

# restaurar (exemplo): copiar um arquivo/dir de volta para ~/.config
cp -a ~/.cache/void-niri/backups/<timestamp>/waybar ~/.config/
```

Restaure apenas o que precisar (o backup guarda o estado anterior dos itens substituídos naquela execução).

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
├── etc/                    # configs de sistema (referência)
├── profiles/               # perfis de instalação (minimal, desktop, development)
├── tests/                  # testes automatizados (deploy, clean install, setup-root, install, doctor)
├── screenshots/            # capturas do ambiente
├── deploy.sh
├── setup-root-void.sh
├── install.sh
├── bootstrap.sh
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
./check.sh --all            # tudo acima
```

Formatação: `shfmt -w` usa as opções de `.editorconfig` (4 espaços, `case` indentado).
Manifesto de dependências: `tests/deps-manifest.tsv` (comando → pacote XBPS → obrigatório/opcional).

Testes:

```sh
bash tests/test_deploy.sh         # --dry-run, --prune, backups (push/pull)
bash tests/test_clean_install.sh  # instalação em HOME/XDG vazios + idempotência
bash tests/test_setup_root.sh     # rollback transacional + idempotência do setup-root
bash tests/test_install.sh        # manifesto, seletor de pacotes, dry-run (root opcional)
bash tests/test_doctor.sh         # diagnóstico em HOME/raiz simulados
```

CI (`.github/workflows/ci.yml`), em push/PR:

- **lint** — sintaxe + ShellCheck (todos os scripts) + shfmt + manifest de dependências;
- **tests** — os cinco testes acima em Ubuntu;
- **clean-install** — os mesmos testes dentro de um container Void Linux (`ghcr.io/void-linux/void-glibc-full`), incluindo os testes privilegiados do `install.sh`.

## Diagnóstico

```sh
./doctor.sh
```

Verifica comandos obrigatórios (`tests/deps-manifest.tsv`), validade da config do Niri, serviços runit habilitados/ativos, D-Bus de sessão, PipeWire, portal configurado, executáveis referenciados nos atalhos (`spawn`/`spawn-sh`) e divergências entre o repositório e os arquivos instalados. Retorna `1` se houver erros (avisos não falham).


## Licença

MIT (veja `LICENSE`).
