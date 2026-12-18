# scripts

Scripts de utilidade do ambiente (Wayland/Niri). São copiados para `~/.config/scripts` pelo `deploy.sh`.

**Fluxo principal**
- `random-wallpaper.sh` — sorteia um wallpaper, aplica com `swaybg` e dispara a regeneração de tema (`--restore` reaplica o último no boot).
- `run-scripts.sh` — gera paleta do wallpaper (pywal) e chama os geradores em `colors/` para atualizar os apps.

**Sessão / tela**
- `lock.sh` / `unlock.sh` — bloqueio de tela (swaylock) com debounce e controle do DND do mako.
- `idle_start.sh` — (re)inicia o swayidle usando `~/.config/swayidle/config`.
- `idle_inhibit.sh` — alterna inibição de idle (“cafeína”), com checagem de áudio em reprodução.
- `dnd-toggle.sh` — liga/desliga o “Não perturbe” do mako.
- `wlsunset.sh` — ajusta temperatura de cor (dia/noite).
- `brightness.sh` — controla brilho do painel (light/brightnessctl).
- `exit.sh` — menu de saída (bloquear, sair, suspender, reiniciar, desligar).

**Captura / mídia**
- `~/.config/niri/scripts/screenshot.sh` — captura tela/janela/região (grim/slurp; geometria da janela via `niri msg`) salvando em `~/Imagens/Screenshots`. (Chamado pelos binds do Niri; não mora em `scripts/`.)
- `record.sh` / `record-chooser.sh` — gravação de tela (gpu-screen-recorder / wl-screenrec) e seletor de fonte.
- `images_convert.sh` / `convert.sh` / `video_frames_extract.sh` — conversões de imagem/vídeo e extração de frames.

**Clipboard / utilitários**
- `clipboard.sh` / `clipboard_toggle.sh` / `cliphist-start.sh` — histórico de clipboard (cliphist) com menu.
- `color_picker.sh` — conta-gotas de cor (grim+slurp) e cópia do valor.
- `audio-start.sh` — garante a stack de áudio (PipeWire/WirePlumber) ativa.
- `android_mirror.sh` — espelha tela do Android via scrcpy.
- `refresh-waybar.sh` — alterna/recarrega a Waybar.
- `osk.sh` — alterna teclado virtual na tela (wvkbd).
- `cadroc_theme.sh` — biblioteca de tema (estado/cores/fonte) usada pelos geradores.

**Subpastas**
- `colors/` — geradores de tema por app (lidos pelo `run-scripts.sh`).
- `lib/` — funções shell reutilizadas.
- `wallpapers/` — utilitários de wallpaper.
- `wvkbd/` — build/config do teclado virtual wvkbd.
