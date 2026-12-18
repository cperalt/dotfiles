# === PATH ===
# mise-managed tools (fzf/eza/bat/zoxide/bun/wt) must be on PATH before
# anything below invokes them directly.
export PATH="${HOMEBREW_PREFIX}/opt/openssl/bin:$PATH" # brew openssl, for native builds
export PATH="$HOME/.local/bin:$PATH"                   # mise + Cursor CLI

# bun (mise-managed runtime; global packages still land in ~/.bun/bin)
export BUN_INSTALL="$HOME/.bun"
export PATH="$BUN_INSTALL/bin:$PATH"

# === Mise (runtime/env manager) — must run before fzf/eza/bat/zoxide ===
eval "$(mise activate zsh)"

# === History ===
HISTFILE=$HOME/.zhistory
SAVEHIST=1000
HISTSIZE=999
setopt inc_append_history # save each command to $HISTFILE right away, but don't pull in other panes' history live
setopt hist_expire_dups_first
setopt hist_ignore_dups
setopt hist_verify

# don't exit the shell (and close the Rex pane) on a stray Ctrl+D
setopt ignore_eof

# === Key bindings & line editing ===
bindkey '^[[A' up-line-or-search # arrow-key history search, multiline-safe
bindkey '^[[B' down-line-or-search

source /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh
source /opt/homebrew/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh

autoload -Uz edit-command-line # Ctrl+X Ctrl+E: edit command line in $EDITOR
zle -N edit-command-line
bindkey '^X^E' edit-command-line

# bar/purple cursor at each prompt (undoes the block cursor nvim leaves behind)
function zle-line-init {
  printf '\033[5 q'
  printf '\033]12;#bb9af7\007'
}
zle -N zle-line-init

autoload -Uz compinit && compinit

# === Zoxide (better cd) ===
eval "$(zoxide init zsh)"
alias cd="z"

# auto-install mise tool versions on cd into a directory that declares them
function chpwd() {
  if [[ -f .mise.toml || -f .tool-versions || -f .nvmrc || -f .node-version ]]; then
    mise install --quiet 2>/dev/null
  fi
}

# === Eza (better ls) ===
alias ls="eza --icons=always -a"

# === FZF ===
eval "$(fzf --zsh)" # key bindings + fuzzy completion

# use fd instead of the default find-based commands
export FZF_DEFAULT_COMMAND="fd --hidden --strip-cwd-prefix --exclude .git"
export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
export FZF_ALT_C_COMMAND="fd --type=d --hidden --strip-cwd-prefix --exclude .git"

_fzf_compgen_path() {
  fd --hidden --exclude .git . "$1"
}
_fzf_compgen_dir() {
  fd --type=d --hidden --exclude .git . "$1"
}

# theme colors
fg="#CBE0F0"
bg="#011628"
bg_highlight="#143652"
purple="#B388FF"
blue="#06BCE4"
cyan="#2CF9ED"
export FZF_DEFAULT_OPTS="--color=fg:${fg},bg:${bg},hl:${purple},fg+:${fg},bg+:${bg_highlight},hl+:${purple},info:${blue},prompt:${cyan},pointer:${cyan},marker:${cyan},spinner:${cyan},header:${cyan}"

show_file_or_dir_preview="if [ -d {} ]; then eza --tree --color=always {} | head -200; else bat -n --color=always --line-range :500 {}; fi"
export FZF_CTRL_T_OPTS="--preview '$show_file_or_dir_preview'"
export FZF_ALT_C_OPTS="--preview 'eza --tree --color=always {} | head -200'"

# per-command fzf preview (cd/export/unset/ssh get custom previews)
_fzf_comprun() {
  local command=$1
  shift
  case "$command" in
    cd)           fzf --preview 'eza --tree --color=always {} | head -200' "$@" ;;
    export|unset) fzf --preview "eval 'echo ${}'"         "$@" ;;
    ssh)          fzf --preview 'dig {}'                   "$@" ;;
    *)            fzf --preview "$show_file_or_dir_preview" "$@" ;;
  esac
}

# === Bat (better cat) ===
export BAT_THEME=tokyonight_night

# === Editor ===
export EDITOR="nvim"

# === Yazi — `y` opens yazi, cd's shell to its exit dir ===
function y() {
	local tmp="$(mktemp -t "yazi-cwd.XXXXXX")" cwd
	yazi "$@" --cwd-file="$tmp"
	if cwd="$(command cat -- "$tmp")" && [ -n "$cwd" ] && [ "$cwd" != "$PWD" ]; then
		builtin cd -- "$cwd"
	fi
	rm -f -- "$tmp"
}

# === Lazygit ===
export LG_CONFIG_FILE="$HOME/.config/lazygit/config.yml"

lg() {
    # per-instance cd-on-exit: avoids racing other lazygit instances (other
    # Rex panes) reading/writing the global state.yml
    local dir_file
    dir_file=$(mktemp -t lazygit-newdir) || { lazygit "$@"; return }

    LAZYGIT_NEW_DIR_FILE="$dir_file" lazygit "$@"

    if [[ -s "$dir_file" ]]; then
        local new_dir
        new_dir=$(<"$dir_file")
        if [[ -d "$new_dir" && "$new_dir" != "$PWD" ]]; then
            cd "$new_dir"
        fi
    fi
    rm -f "$dir_file"
}

# Reset the CURRENT worktree's DB by re-cloning from mortgage_pos (no docker; uses mise's POSTGRES_DB)
resetWorktreeDB() {
  if [ "$POSTGRES_DB" = "mortgage_pos" ] || [ -z "$POSTGRES_DB" ]; then
    echo "POSTGRES_DB is '$POSTGRES_DB' — run this from an isolated worktree."; return 1
  fi
  PGPASSWORD=pass psql -h 127.0.0.1 -p 54320 -U user -d postgres \
    -c "DROP DATABASE IF EXISTS \"$POSTGRES_DB\" WITH (FORCE)" \
    -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname='mortgage_pos' AND pid <> pg_backend_pid()" \
    -c "CREATE DATABASE \"$POSTGRES_DB\" TEMPLATE mortgage_pos" \
  && pnpm run migrate
}

# === wt (worktrunk) shell integration ===
if command -v wt >/dev/null 2>&1; then eval "$(command wt config shell init zsh)"; fi

# === Aliases ===
alias wtn="wt switch --create"
alias wtr="wt remove"
alias wtl="wt list"
alias wts="wt switch"
# Worktree with its own DB (the pre-start isolatedDb hook reads WT_DB_ISOLATED)
alias wtdb='WT_DB_ISOLATED=1 wt switch --create'
# Remove a stack's leftover branches (<prefix> and <prefix>-*): only merged ones are deleted,
# and branches checked out in a worktree are skipped so no worktree gets removed.
wtrs() {
  [ -n "$1" ] || { echo "usage: wtrs <stack-prefix>"; return 1; }
  local -a checked_out branches
  checked_out=(${(f)"$(git worktree list --porcelain | sed -n 's|^branch refs/heads/||p')"})
  branches=(${(f)"$(git branch --list "$1" "$1-*" --format='%(refname:short)')"})
  branches=(${branches:|checked_out})
  (( ${#branches} )) || { echo "No leftover branches matching $1 or $1-*"; return 0; }
  wt remove "${branches[@]}"
}
alias zsh="nvim ~/.zshrc"
alias zshr="source ~/.zshrc"
alias boo="nvim ~/.config/ghostty/config"
alias gs="git status"
alias nrd="npm run dev"
alias nrl="npm run dev:live"
alias ghd="gh dash"
alias dot="cd ~/.dotfiles"
alias cc="claude"
alias ccc="claude --continue"
alias ompr="omp -r"
alias nv="nvim"
alias dfa="mise bootstrap dotfiles apply"
alias c="clear"
alias q="exit"

# === Sensitive env vars / local overrides — sourced last so it can override
# anything above ===
[[ -f "${HOME}/.dotfiles/home/.env.zsh" ]] && source "${HOME}/.dotfiles/home/.env.zsh"

# === Starship prompt ===
eval "$(starship init zsh)"
