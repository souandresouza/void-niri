# defaults

Arquivos de tema padrão (fallback) usados pelo `deploy.sh`.

Quando um arquivo de tema gerado por paleta (cores do wallpaper) não existe em `~/.config`, o deploy semeia a partir daqui para o ambiente funcionar antes da primeira geração (`run-scripts.sh` / `--generate`). Esses arquivos não são a “fonte viva”: a fonte viva é gerada em `~/.cache/wal/` + scripts em `.config/scripts/colors/`.
