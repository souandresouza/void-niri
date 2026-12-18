# Troubleshooting

Problemas comuns ao instalar/rodar o void-niri (Void Linux + Niri), e como
resolver.

## O niri não inicia / cai para o tty

```sh
niri validate --config ~/.config/niri/config.kdl
```

Se o erro for de config KDL, corrija a linha indicada. Para ver logs da sessão,
confira `~/.local/share/niri/` (se habilitado) ou a saída no tty.

## Sem barra / notificação / launcher

Confirme que os pacotes estão instalados e que os processos subiram:

```sh
pgrep -a waybar
pgrep -a mako
which rofi grim slurp swaybg swayidle swaylock wl-copy cliphist
```

A waybar usa módulos `niri/workspaces` e `niri/window` (requer Waybar com suporte a Niri).

## Sem áudio (pavucontrol / wpctl vazios)

A sessão precisa de um **D-Bus de sessão** (veja “Sem som / Portais” abaixo) e
do PipeWire rodando:

```sh
pgrep -a pipewire
pgrep -a wireplumber
pgrep -a pipewire-pulse
wpctl status
```

Sobe manualmente (o `~/.config/scripts/audio-start.sh` faz isso no autostart):

```sh
~/.config/scripts/audio-start.sh
```

## Sem som / Portais / “Failed to connect to bus” / apps travam

Causa: a sessão Niri subiu **sem** um D-Bus de sessão (comum quando o greeter
lança o compositor direto). Confirme:

```sh
echo "$DBUS_SESSION_BUS_ADDRESS"
pgrep -a xdg-desktop-portal
```

Se o endereço estiver vazio, a sessão não tem bus. A correção permanente é
iniciar o Niri por um wrapper com D-Bus (o `setup-root-void.sh` configura isso):

```sh
dbus-run-session -- niri --session
```

Depois faça logout/login — todos os apps (mako, portais, pavucontrol, etc.)
voltam a enxergar o bus. Se o portal de screencast falhar, confira também
`/etc/xdg/xdg-desktop-portal/niri-portals.conf` (preferir portal GNOME).

## Monitor não aparece / posição errada

A configuração de saídas fica em `~/.config/niri/config.kdl` (blocos `output`).
Liste as saídas detectadas e ajuste:

```sh
niri msg outputs
# ou: wlr-randr
```

O Niri faz hot-reload do config ao salvar. Guia completo por GPU, múltiplos
monitores, HiDPI e suspensão/retomada: [`hardware.md`](hardware.md).

## Teclado numérico não funciona

O teclado numérico é controlado pelo `numlock`. O config já define `numlock` no
bloco `input.keyboard`; se ainda assim não ligar, force:

```sh
numlockx on   # XWayland
```

## Script que depende de Python

O gerador de tema do Telegram usa Python 3:

```sh
sudo xbps-install -S python3
```

## Rede / Wi-Fi

Sem systemd, o jeito suportado no Void é o NetworkManager:

```sh
sudo xbps-install -S NetworkManager
sudo ln -s /etc/sv/NetworkManager /var/service/
```

Depois use `nmtui` ou `nm-connection-editor` (o atalho SUPER+N abre o nmtui).

## Grim/slurp não captura

`grim` e `slurp` funcionam em compositores wlroots e também no Niri (via
protocolos de screencopy). Se falharem:

```sh
grim /tmp/test.png && echo ok
```

Se `grim` reclamar de permissão/Wayland, confirme que está numa sessão Wayland
(`echo $WAYLAND_DISPLAY`). Para screencast, prefira `gpu-screen-recorder` com
portal (`~/.config/scripts/record.sh --gpu`).

## Diagnóstico rápido

Primeiro rode o diagnóstico automatizado (fora da sessão ou dentro dela):

```sh
./doctor.sh
```

Checks manuais:

```sh
./detect-hardware.sh                                # GPU/firmware/notebook/saídas (somente leitura)
niri validate --config ~/.config/niri/config.kdl   # config ok?
niri msg outputs                                    # monitores vistos
pgrep -a pipewire                                   # áudio
echo "$DBUS_SESSION_BUS_ADDRESS"                    # bus de sessão
```

Para validar apenas as configurações e scripts, rode
`./validate-configs.sh --installed`. O `doctor.sh` também separa driver
instalado, módulo carregado, renderizador, sessão Wayland e Niri com
aceleração; veja a matriz e a explicação das camadas em
[`hardware.md`](hardware.md).
