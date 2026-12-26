# Tool integrations. `eval "$(tool init zsh)"` starts a process every shell;
# instead the output is cached and regenerated only when the tool changes.

# _cache_publish <file> <command…>: replace <file> (and its .zwc) with the command's output, only if
# the command succeeds and prints valid zsh. Built in a private folder, so parallel shells don't mix.
_cache_publish() {
  local file=$1 dir; shift
  dir=$(mktemp -d "$ZSH_CACHE_DIR/.new.XXXXXX" 2>/dev/null) || return 1
  local new=$dir/${file:t}
  { {
    "$@" >| "$new" && [[ -s $new ]] && zcompile "$new" &&
      command rm -f "$file.zwc" && command mv -f "$new" "$file" && command mv -f "$new.zwc" "$file.zwc"
  } always { command rm -rf "$dir" } } 2>/dev/null
}

# _cached_source <name> <command…>
_cached_source() {
  local name=$1; shift
  (( $+commands[$1] )) || return 0
  local cache=$ZSH_CACHE_DIR/$name.zsh
  if [[ ! -s $cache || $commands[$1] -nt $cache ]]; then
    _cache_publish "$cache" "$@"   # failed: keep the old cache, try again in the next shell
  fi
  [[ ! -s $cache ]] || source "$cache"
}

# _cached_completion <cmd> <command…>: writes _<cmd> into the completions dir
# (in fpath before compinit). Generated in the background the first time.
_cached_completion() {
  local cmd=$1; shift
  (( $+commands[$cmd] )) || return 0
  local file=$ZSH_CACHE_DIR/completions/_$cmd
  [[ -s $file && ! $commands[$cmd] -nt $file ]] && return 0
  { _cache_publish "$file" "$@" } &!
}

_cached_source zoxide  zoxide init zsh                 # z <dir>, zi (interactive)
_cached_source fzf     fzf --zsh                       # Ctrl-T files, Ctrl-R history, Alt-C cd
# atuin's init runs `atuin uuid` (a process, ~10 ms) unless a session id is set: make the
# same UUIDv7 (ms timestamp, version 7, random) here instead.
# shortcut: $RANDOM, not crypto-grade; fine for a session id. Drop this if atuin changes the format.
if (( $+commands[atuin] )) && [[ -z $ATUIN_SESSION || $ATUIN_SHLVL != $SHLVL ]]; then
  zmodload zsh/datetime
  typeset -i _ms=$(( EPOCHREALTIME * 1000 ))
  printf -v ATUIN_SESSION '%012x7%03x%x%03x%04x%04x%04x' $_ms $(( RANDOM & 0xfff )) \
    $(( 8 + (RANDOM & 3) )) $(( RANDOM & 0xfff )) $RANDOM $RANDOM $RANDOM
  export ATUIN_SESSION ATUIN_SHLVL=$SHLVL
  unset _ms
fi
_cached_source atuin   atuin init zsh --disable-up-arrow  # Ctrl-R: atuin history search (after fzf, so it wins)
_cached_source direnv  direnv hook zsh                 # per-project .envrc
_cached_source mise    mise activate zsh               # runtime versions (if you use mise)

# Ghostty injects its integration only into the shell it starts itself, so `reload` (exec zsh) lost it.
# Loading it twice is a no-op. Not in tmux: it owns the title, and the ssh/sudo wrappers are for xterm-ghostty.
if [[ $TERM == xterm-ghostty && -z $TMUX && -r $GHOSTTY_RESOURCES_DIR/shell-integration/zsh/ghostty-integration ]]; then
  source "$GHOSTTY_RESOURCES_DIR/shell-integration/zsh/ghostty-integration"
fi

_cached_completion kubectl kubectl completion zsh
_cached_completion helm    helm completion zsh
_cached_completion gh      gh completion -s zsh
_cached_completion uv      uv generate-shell-completion zsh
_cached_completion k9s     k9s completion zsh
_cached_completion kind    kind completion zsh

# terraform ships bash-style completion only
if (( $+commands[terraform] )); then
  autoload -Uz bashcompinit && bashcompinit
  complete -o nospace -C "$commands[terraform]" terraform
fi
