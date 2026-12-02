# Zsh and Powerlevel10k

Optional Zsh + Zinit + Powerlevel10k + `fzf-tab` + `zoxide` shell setup using
[`config/zshrc`](../config/zshrc).

> [!NOTE]
> The CM4 Core, Plasma Bigscreen, and Niri + Dux images already preinstall
> `zsh`, `git`, `fzf`, `zoxide`, and `ttf-meslo-nerd`. Install
> `ttf-jetbrains-mono-nerd` or run the `pacman` command below on a manual
> install.

---

## Packages

Everything is in the official Arch Linux ARM repositories:

```bash
sudo pacman -S --needed zsh git fzf zoxide ttf-jetbrains-mono-nerd
```

## Config

Back up any existing `~/.zshrc`, then copy [`config/zshrc`](../config/zshrc)
into place:

```bash
cp config/zshrc ~/.zshrc
```

On first interactive launch, Zinit clones and compiles the plugins and runs the
Powerlevel10k configuration wizard. On a 1280x720 5-inch display, **enabling
Transient Prompt** reclaims substantial vertical space by collapsing older
prompts to a single line.

If a plugin fails to download on first launch (which happened occasionally with
`fzf-tab`), install it manually:

```bash
zsh -i -c 'zinit light Aloxaf/fzf-tab'
ls ~/.local/share/zinit/plugins/     # expect five entries
```

The five plugin directories correspond to `romkatv/powerlevel10k`,
`zsh-users/zsh-syntax-highlighting`, `zsh-users/zsh-completions`,
`zsh-users/zsh-autosuggestions`, and `Aloxaf/fzf-tab`.

## Validate before switching shells

A broken `~/.zshrc` can lock you out of SSH, because SSH invokes your login
shell. Verify syntax and startup first:

```bash
zsh -n ~/.zshrc
zsh -i -c 'echo ok'
```

Only after both succeed, switch your default shell:

```bash
sudo chsh -s /usr/bin/zsh "$USER"
```
