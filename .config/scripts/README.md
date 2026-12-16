# scripts

Scripts de utilidade do ambiente (Wayland/Niri). São copiados para `~/.config/scripts` pelo `deploy.sh`.

## Principais

- `run-scripts.sh` — regenera a paleta (pywal) a partir do wallpaper e atualiza temas dos apps (`colors/*-colors.sh`).
- `random-wallpaper.sh` — sorteia/aplica wallpaper (swaybg) e dispara `run-scripts.sh`; `--restore` reaplica o último.
- `lock.sh` / `unlock.sh` — bloqueio de tela (swaylock) com debounce e integração com DND do mako.
- `idle_start.sh` / `idle_inhibit.sh` — inicia/alternar inibição do swayidle.
- `take-screenshot.sh` / `screenshot.sh` — capturas de tela (grim/slurp/satty).
- `record.sh` / `record-chooser.sh` — gravação de tela (gpu-screen-recorder / wl-screenrec).
- `clipboard.sh` / `clipboard_toggle.sh` / `cliphist-start.sh` — histórico de clipboard (cliphist + rofi/fzf).
- `brightness.sh`, `wlsunset.sh`, `audio-start.sh` — brilho, temperatura de cor e áudio.
- `exit.sh` — menu de saída/sessão.
- `refresh-waybar.sh` — recarrega a Waybar.

## Subpastas

- `colors/` — geradores de tema por app (lêem `~/.cache/wal/`).
- `lib/` — bibliotecas auxiliares usadas por outros scripts.
- `wallpapers/` — utilitários/geradores de wallpapers.
- `wvkbd/` — build/config do teclado virtual wvkbd.
