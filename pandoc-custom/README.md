# Pandoc Custom

Custom pandoc readers/writers have to be defined under `~/.local/share/pandoc/custom`.

## Install

Link `custom` to `~/.local/share/pandoc/custom`, rather than somewhere in `~/.config`:

```bash
ln -s "${PWD}/custom" "${XDG_DATA_HOME}/pandoc/custom"
```
