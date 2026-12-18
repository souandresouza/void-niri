# Perfis de instalação

Cada perfil é um diretório em `profiles/<nome>/` com arquivos opcionais:

- `packages.txt` — substitui a lista base `void_install_pkgs.txt` para o perfil
  (uma linha por pacote XBPS; linhas em branco/`#` ignoradas);
- `extra-packages.txt` — pacotes adicionais somados à lista base (ou do
  `packages.txt`), sem duplicatas;
- `components.txt` — componentes executados por padrão quando nenhuma flag de
  componente é passada (`pkgs`, `deploy`, `system`).

Perfis incluídos:

- `minimal` — `packages.txt` próprio com o essencial para a sessão Niri;
- `desktop` — sem `packages.txt` próprio: usa `void_install_pkgs.txt` completo;
- `development` — desktop completo + `extra-packages.txt` (`gdb`, `tmux`, `nodejs`).

Uso:

```sh
sh ./install.sh --list-profiles
sh ./install.sh --check-manifest --profile minimal   # sem root
sudo sh ./install.sh --profile minimal               # componentes do perfil
sudo sh ./install.sh --dry-run --profile development  # prévia sem alterar nada
```

Flags explícitas de componente (`--pkgs`, `--deploy`, `--system`, `--all`)
têm precedência sobre `components.txt` do perfil. Ex.:

```sh
sudo sh ./install.sh --profile minimal --deploy      # só deploy do usuário
```
