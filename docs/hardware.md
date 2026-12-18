# Hardware e compatibilidade

Guia prático para rodar o Niri + Wayland no Void Linux em diferentes GPUs,
notebooks, múltiplos monitores, telas HiDPI e ciclos de suspensão/retomada.

A configuração deste repositório **não fixa nomes de saída** (veja o bloco
comentado em `~/.config/niri/config.kdl`): o Niri detecta as saídas
automaticamente. Os exemplos abaixo são para ajustar modo, posição e escala
quando necessário.

## Diagnóstico rápido

Pré-voo automático (somente leitura, funciona sem root e nunca instala nada):

```sh
sh ./install.sh --detect-hardware      # ou: ./detect-hardware.sh
# opcional: compara sugestões com o manifesto de um perfil
./detect-hardware.sh --manifest profiles/minimal/packages.txt
# ou: sh ./install.sh --detect-hardware --profile minimal
```

Ele lê `/sys/bus/pci/devices`, `/sys/class/drm`, `/proc/cpuinfo`, bateria e
DMI, mostra GPU/driver/CPU/formato/saídas conectadas e separa pacotes
sugeridos já presentes no manifesto dos ausentes. O `install.sh` executa o
mesmo pré-voo antes de instalar e no `--dry-run`; sugestões de hardware são
apenas informativas (NVIDIA proprietária, Vulkan, VA-API, firmware etc. não
são instalados automaticamente).

Comandos manuais complementares:

```sh
# Config válida? (o Niri também recarrega o config ao salvar)
niri validate --config ~/.config/niri/config.kdl

# Saídas detectadas, modos atuais e escalas
niri msg outputs

# GPU / driver em uso
lspci -nnk | grep -A3 -E 'VGA|3D|Display'
dmesg | grep -Ei 'amdgpu|i915|xe|nouveau|nvidia|drm'

# Sessão e diagnóstico do repositório
echo "$WAYLAND_DISPLAY"; echo "$XDG_SESSION_TYPE"
./doctor.sh

# Opcional: ferramentas de Vulkan/VA-API
sudo xbps-install -S vulkan-loader Vulkan-Tools
vulkaninfo --summary
```

No Niri o comando de referência para telas é `niri msg outputs` (não
`xrandr`, que só enxerga o XWayland). `wlr-randr` também pode listar saídas,
mas nem toda versão do Niri implementa controle de saída via
wlr-output-management.

## Drivers e firmware por GPU

Pacotes básicos já presentes em `void_install_pkgs.txt`: `mesa-dri`,
`xf86-video-amdgpu`, `linux-firmware`, `linux-firmware-amd`,
`linux-firmware-intel`, `xwayland-satellite`, `sof-firmware`.

### AMD

- Kernel: módulo `amdgpu` (incluído no kernel do Void).
- Firmware: pacote `linux-firmware-amd`.
- Wayland/OpenGL: `mesa-dri` (já instalado).
- XWayland/Xorg: `xf86-video-amdgpu` (já instalado).
- Vulkan e decodificação de vídeo (recomendados, se disponíveis):

```sh
sudo xbps-install -S mesa-vulkan-radeon vulkan-loader mesa-vaapi
# alternativas/legado: libva-mesa-driver, radeontop (diagnóstico)
```

- Verifique `dmesg | grep -i amdgpu` por erros de firmware. Em GPUs muito
  novas, atualize o kernel/firmware antes de culpar o Niri.

### Intel

- Kernel: `i915` (ou `xe` em gerações mais novas).
- Firmware: `linux-firmware-intel`.
- Wayland/OpenGL: `mesa-intel-dri` (ou `mesa-dri`, conforme o pacote do Void).
- Decodificação de vídeo (VA-API):
  - gerações recentes: `intel-media-driver`;
  - gerações antigas: `libva-intel-driver`.
- Vulkan:

```sh
sudo xbps-install -S mesa-vulkan-intel vulkan-loader
```

- Verifique `dmesg | grep -Ei 'i915|xe'` por falhas de firmware/GUC.

### NVIDIA

O driver proprietário NVIDIA **não está** na lista base do repositório e
depende do repositório nonfree do Void. O suporte Wayland/Niri exige driver
recente com KMS ativado.

```sh
# Habilite o repositório nonfree do Void (pacote void-repo-nonfree) e então:
xbps-query -Rs nvidia | grep -E 'nvidia(-dkms|-open)?-'
# Instale o pacote correspondente ao seu kernel/driver (ex.: nvidia ou nvidia-dkms)
sudo xbps-install -S nvidia
```

- Ative o modesetting do KMS no boot (`nvidia_drm.modeset=1`, e em drivers
  recentes também `nvidia_drm.fbdev=1`) nos parâmetros do kernel do seu
  bootloader.
- Se o kernel for atualizado, garanta que o módulo NVIDIA foi reconstruído
  (pacote `-dkms` ou reinstale o driver).
- Opcional para aceleração de vídeo em navegadores:
  `nvidia-vaapi-driver` (com suporte a VA-API/NVDEC).
- Sintomas comuns sem KMS: tela preta, Wayland caindo para X11/XWayland,
  `niri msg outputs` vazio ou erros de GBM/EGL no log da sessão.
- Em notebooks Optimus (GPU híbrida), o Niri detecta as saídas do driver
  ativo; prefira o driver proprietário apenas se o suporte Mesa/nouveau não
  atender. Considere `bbswitch`/`bumblebee` somente se souber o que está
  fazendo (não fazem parte deste setup).

### Outros hardwares

- Virtualização: QEMU/VirtIO/VMware usam `mesa-dri` + `vulkan-loader` e
  `mesa-vulkan-lavapipe` (Vulkan em software); para SPICE/virtio-gpu siga a
  documentação do Void.
- Firmware de áudio em notebooks recentes: `sof-firmware` (já incluso).
- Consulte `void_install_guide.md` e ajuste `void_install_pkgs.txt` ao seu
  hardware antes de instalar em uma máquina nova.

## Notebooks e múltiplos monitores

### Adicionar blocos `output`

Rode `niri msg outputs` e copie os nomes reais (ex.: `eDP-1`, `HDMI-A-1`,
`DP-1`). No `~/.config/niri/config.kdl`, descomente/adicione:

```kdl
output "eDP-1" {
    mode "1920x1080@60.000"
    scale 1.25
    position x=0 y=0
}

output "HDMI-A-1" {
    mode "2560x1440@74.971"
    scale 1
    position x=1440 y=0
    // variável: variable-refresh-rate true
}
```

- `position`: coordenadas no espaço lógico; monitores lado a lado não devem
  se sobrepor. Use `niri msg outputs` para conferir a geometria resultante.
- `mode`: use um modo listado por `niri msg outputs`; prefira a taxa de
  atualização desejada.
- `scale`: veja a seção HiDPI abaixo.
- Salvar o arquivo já recarrega a config; se algo ficar estranho,
  `niri validate --config ~/.config/niri/config.kdl` aponta o erro.
- Hotplug: ao conectar/desconectar o monitor, confira novamente
  `niri msg outputs`. Se a saída externa não aparecer, verifique drivers,
  firmware, adaptador/cabo e `dmesg`.

### Notebook (tampa, brilho e vídeo)

- Brilho: atalhos `XF86MonBrightnessUp/Down` usam
  `~/.config/scripts/brightness.sh` (via `light`, com fallback
  `brightnessctl`; ambos estão em `void_install_pkgs.txt`). Teste com
  `~/.config/scripts/brightness.sh get` e `... up`. Se `light` falhar com
  permissão, verifique as regras udev do pacote e se o serviço `elogind` está
  ativo.
- Som: `audio-start.sh` sobe PipeWire/WirePlumber no login. Em notebooks com
  microfone/auto-falante problemáticos, confira `sof-firmware` e
  `dmesg | grep -Ei 'sof|snd'`.
- Teclado/teclas multimídia: os binds em `config.kdl` cobrem volume, mudo,
  brilho e player (`wpctl` e `playerctl`). Teclas que não geram evento
  `XF86*` podem ser remapeadas com `keyd`/`kanata` (não faz parte do setup).

## HiDPI e escala fracionária

O Niri trabalha com escala por saída. Ajuste `scale` no bloco `output`:

```kdl
output "eDP-1" {
    scale 2        // ideal para painéis 4K pequenos (ex.: 13-14")
    // scale 1.5   // fracionário: pode borrar apps XWayland
}
```

- **Wayland nativo** (GTK, Qt, kitty, Waybar, Niri): segue a escala da saída.
  Qt já usa `QT_QPA_PLATFORM "wayland;xcb"` e
  `QT_AUTO_SCREEN_SCALE_FACTOR "1"` no `config.kdl`; GTK usa Wayland.
- **XWayland/X11**: apps antigos podem ficar borrados com escala fracionária.
  Prefira escala inteira (`1` ou `2`) ou ative o modo Wayland nativo do app
  (ex.: `MOZ_ENABLE_WAYLAND=1` já definido para Firefox).
- **Cursor**: o tamanho lógico vem de `XCURSOR_SIZE` no bloco `environment`
  do `config.kdl` (padrão 24). Em telas HiDPI com cursor pequeno, aumente
  (ex.: 36/48) e salve; o Niri recarrega a config.
- **Espaçamentos/tamanho de janela**: `layout.gaps` e `preset-column-widths`
  usam pixels lógicos e se adaptam à escala da saída.
- **Fontes**: para Waybar/rofi/kitty, ajuste o tamanho nas respectivas
  configs (ex.: `~/.config/kitty/kitty.conf`, `~/.config/waybar/style.css`)
  se o texto ficar pequeno/grande demais após mudar a escala.
- **Screenshots**: os atalhos chamam
  `~/.config/niri/scripts/screenshot.sh`, que usa `niri msg`/`grim`; após
  mudar a escala, teste os modos `all`, `monitor`, `region` e `window`.

## Suspensão e retomada

O setup usa `elogind` (logind sem systemd) e `swayidle`:

- `~/.config/swayidle/config`:
  - `timeout 300 lock.sh` bloqueia após 5 min;
  - `timeout 900 'loginctl suspend'` suspende após 15 min (ajuste o tempo ou
    comente a linha se não quiser suspensão automática);
  - `before-sleep lock.sh` bloqueia antes de suspender/hibernar;
  - `after-resume unlock.sh` restaura o DND do mako ao voltar;
  - `unlock` chama `unlock.sh`.
- O menu `Super+M` → **Suspender** também chama `loginctl suspend`.
- `swayidle` é iniciado por `~/.config/scripts/idle_start.sh` no autostart
  do Niri; ele usa `-w -C ~/.config/swayidle/config`.

Teste manualmente:

```sh
loginctl suspend
# ao voltar:
niri msg outputs
~/.config/scripts/brightness.sh init     # restaura o brilho salvo
```

Se não suspender:

```sh
sv status elogind          # ou: ls -l /var/service/elogind
loginctl suspend           # erro? veja o journal/saída
cat /sys/power/state       # deve listar "mem" para suspender
dmesg | tail -50
```

Se a tela voltar preta/em resolução errada:

- confira `niri msg outputs` e `dmesg | grep -Ei 'drm|amdgpu|i915|xe|nvidia'`;
- force a restauração do wallpaper com
  `~/.config/scripts/random-wallpaper.sh --restore` (também roda no login);
- em GPUs NVIDIA, atualize o driver e verifique `nvidia_drm.modeset=1`; se
  o driver suportar, avalie `NVreg_PreserveVideoMemoryAllocations=1` em
  `/etc/modprobe.d/` (consulte a documentação da sua versão do driver);
- em AMD/Intel, atualize kernel/firmware e teste com outro cabo/porta.

**Hibernação** não é configurada por padrão: exige swap/partição de swap do
tamanho adequado, parâmetros de `resume` do kernel/initramfs e suporte do
driver. Prefira suspender (`mem`) até validar a hibernação manualmente.
