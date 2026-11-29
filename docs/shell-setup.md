# zsh and Powerlevel10k

## Packages

Everything is in the official repos; no AUR needed:

```bash
sudo pacman -S --needed zsh git fzf zoxide ttf-jetbrains-mono-nerd
```

## Config

[config/zshrc](../config/zshrc) is a Zinit + Powerlevel10k + fzf-tab + zoxide
setup. Back up any existing `~/.zshrc`, then copy the example into place:

```bash
cp config/zshrc ~/.zshrc
```

On first interactive launch Zinit clones and compiles the plugins, then the
Powerlevel10k wizard runs. On a 1280x720 5-inch panel, **Transient prompt is worth
enabling** — it collapses old prompts back to a single line and reclaims a
surprising amount of vertical space.

If a plugin silently fails to download (fzf-tab did for us), install it directly:

```bash
zsh -i -c 'zinit light Aloxaf/fzf-tab'
ls ~/.local/share/zinit/plugins/     # expect six entries
```

## Validate before you switch shells

A broken zsh locks you out of SSH, because SSH uses your login shell. Check first:

```bash
zsh -n ~/.zshrc
zsh -i -c 'echo ok'
```

Only then `sudo chsh -s /usr/bin/zsh $USER`.
