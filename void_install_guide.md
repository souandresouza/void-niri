# Guia de instalação — Void Linux + Niri

Este guia instala um sistema Void Linux limpo e aplica os dotfiles Niri deste
repositório. A lista `void_install_pkgs.txt` contém os pacotes.

## 0) O que é cada arquivo

- `void_install_guide.md`: este guia (comandos + decisões).
- `void_install_pkgs.txt`: pacotes para instalar no Void.
- `.config/` + `defaults/` + `deploy.sh`: dotfiles do Niri/Wayland.
- `setup-root-void.sh`: configura sessão (dbus-run-session + niri), greetd e serviços runit.

## 1) Boot do instalador

1. Grave a ISO `void-live-x86_64-*.iso` (glibc).
2. Boot em modo UEFI.
3. Faça login como `root` (senha padrão: `voidlinux`).

## 2) Particionamento (UEFI, BIOS, MBR/GPT)

Consulte o guia do Void; este repo não impõe layout de disco.

## 3) Instalar pacotes (chroot / sistema novo)

Depois do base instalado e dentro do chroot:

```sh
# copie o repo para dentro do sistema (ou git clone)
git clone https://github.com/souandresouza/void-niri.git
cd void-niri
xargs -a void_install_pkgs.txt xbps-install -Suy
```

> Nota: rode `sh ./install.sh --detect-hardware` antes de instalar e ajuste
> `void_install_pkgs.txt`/perfil ao seu hardware (firmware, GPU, notebook). O
> pré-voo é somente leitura: sugere pacotes (Vulkan/VA-API, NVIDIA nonfree,
> firmware) mas não instala nada automaticamente. Detalhes em
> [`docs/hardware.md`](docs/hardware.md).

## 4) Serviços (runit)

```sh
ln -s /etc/sv/dbus /var/service/
ln -s /etc/sv/elogind /var/service/
ln -s /etc/sv/NetworkManager /var/service/
ln -s /etc/sv/greetd /var/service/        # login via greetd/tuigreet
ln -s /etc/sv/polkitd /var/service/
```

> O `setup-root-void.sh` (passo 5) também habilita esses serviços de forma idempotente.

## 5) Sessão Niri com D-Bus

O Niri (e portais/mako/pipewire) precisa de um barramento de sessão. Use o
wrapper instalado pelo `setup-root-void.sh`, que cria a sessão:

```sh
sudo ./setup-root-void.sh "$USER"
```

Isso grava `/usr/share/wayland-sessions/niri.desktop` com
`Exec=dbus-run-session -- niri --session`, configura o greetd/tuigreet e protege
contra sobrescrita. O autologin inicial fica desativado por padrão (veja `etc/greetd/config.toml`).

## 6) Deploy dos dotfiles

Como usuário normal:

```sh
./deploy.sh
```

## 7) Portais (screencast/compartilhamento)

Para screencast no Niri, prefira o portal GNOME. Referência em
`etc/xdg/xdg-desktop-portal/niri-portals.conf` (copie para
`~/.config/xdg-desktop-portal/niri-portals.conf` ou `/etc/xdg/xdg-desktop-portal/`).

> Login/greeter: o stack padrão é **greetd + tuigreet** (não SDDM). O `setup-root-void.sh` configura o greetd; não baixa binário de tuigreet da internet (use o pacote do Void ou `./bin/tuigreet` verificado).

## 8) Verificação

```sh
niri validate --config ~/.config/niri/config.kdl
niri msg outputs
```
