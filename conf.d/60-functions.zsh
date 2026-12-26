# General helpers.

mkcd() { mkdir -p -- "$1" && cd -- "$1" }

# extract any archive
extract() {
  [[ -f $1 ]] || { print -u2 "extract: no such file: $1"; return 1 }
  case ${1:l} in
    *.tar.gz|*.tgz)   tar xzf "$1" ;;
    *.tar.bz2|*.tbz2) tar xjf "$1" ;;
    *.tar.xz|*.txz)   tar xJf "$1" ;;
    *.tar.zst)        tar --zstd -xf "$1" ;;
    *.tar)            tar xf "$1" ;;
    *.zip)            unzip -q "$1" ;;
    *.gz)             gunzip "$1" ;;
    *.bz2)            bunzip2 "$1" ;;
    *.xz)             unxz "$1" ;;
    *.7z)             7z x "$1" ;;
    *) print -u2 "extract: unknown archive: $1"; return 1 ;;
  esac
}

# port <n>: who is listening on a port; ports: everything listening
port()  { lsof -nP -iTCP:"$1" -sTCP:LISTEN }
ports() { lsof -nP -iTCP -sTCP:LISTEN | awk 'NR==1 || !seen[$1 $9]++' }

myip()  { curl -fsS https://ifconfig.me; echo }
serve() { python3 -m http.server "${1:-8000}" }                 # serve the current dir
json()  { (( $# )) && jq . "$@" || jq . }                        # pretty JSON from file or pipe
b64e()  { print -n "$*" | base64 }
b64d()  { print -n "$*" | base64 -d; echo }
uuid()  { python3 -c 'import uuid; print(uuid.uuid4())' }
cheat() { curl -fsS "https://cht.sh/$*" }                        # cheat tar, cheat python/list

# venv: create (uv if available) and activate ./.venv; `venv` again just activates
venv() {
  if [[ ! -d .venv ]]; then
    if (( $+commands[uv] )); then uv venv -q .venv; else python3 -m venv .venv; fi
  fi
  source .venv/bin/activate
}

# fix-history: repair "zsh: corrupt history file" (e.g. after a hard power-off)
fix-history() {
  local f=${HISTFILE:-$HOME/.zsh_history} bak=${HISTFILE:-$HOME/.zsh_history}.corrupt-$(date +%Y%m%d-%H%M%S)
  [[ -f $f ]] || { print -u2 "no history file at $f"; return 1 }
  # drop NUL bytes and control characters (what a hard power-off leaves behind),
  # keep tabs, newlines and UTF-8 text
  mv "$f" "$bak" && LC_ALL=C tr -d '\000-\010\013\014\016-\037' < "$bak" > "$f" && chmod 600 "$f" && fc -R "$f" &&
    print -P "%F{cyan}›%f history repaired ($(( $(wc -l < "$f") )) lines kept); damaged copy: ${bak/#$HOME/~}"
}

# zbench: measure shell startup (10 runs)
zbench() {
  zmodload zsh/datetime
  local s; repeat ${1:-10} { s=$EPOCHREALTIME; zsh -i -c exit >/dev/null 2>&1; printf '%.0f ms\n' $(( (EPOCHREALTIME - s) * 1000 )) }
}

# secret-add NAME: store a credential in the git-ignored secrets file
# (prompted without echo, never in history or in this repo)
secret-add() {
  local name=$1 file=${ZSH_SECRETS_FILE:-$XDG_CONFIG_HOME/zsh/secrets.zsh} value tmp line
  [[ $name == [A-Z_][A-Z0-9_]# ]] || { print -u2 "usage: secret-add NAME (UPPER_CASE)"; return 1 }
  IFS= read -rs "value?$name: " || { print -u2 "\nsecret-add: cancelled, nothing changed"; return 1 }
  echo
  file=${file:A}   # a symlinked secrets file stays a symlink
  [[ ! -d $file ]] || { print -u2 "secret-add: $file is a folder"; return 1 }
  line="export $name=${(qq)value}"
  command mkdir -p "${file:h}" && tmp=$(mktemp "$file.XXXXXX") || return 1   # mktemp: mode 600
  {
    { [[ ! -e $file ]] || awk -v p="export $name=" 'index($0, p) != 1' "$file" >| "$tmp" } &&
      print -r -- "$line" >> "$tmp" && [[ $(tail -n 1 "$tmp") == "$line" ]] &&   # print hides a full disk
      command mv -f "$tmp" "$file" ||
      { print -u2 "secret-add: could not write $file, nothing changed"; return 1 }
  } always { command rm -f "$tmp" }
  export "$name=$value"
  print -P "%F{cyan}›%f $name saved to ${file/#$HOME/~} (mode 600)"
}

# ---------- per-project environment (direnv + sops) ----------
# envinit: give this folder a one-line .envrc (`layout project`, defined in
# direnv/direnvrc): loads .env / .env.sops and activates .venv or venv
envinit() {
  if [[ -f .envrc ]]; then print -u2 ".envrc exists:"; cat .envrc; return 1; fi
  print -r -- 'layout project' > .envrc && direnv allow . && print -P "%F{cyan}›%f .envrc created and allowed"
}

# env-encrypt [file]: encrypt .env into .env.sops with your age key (make -C <zsh repo> age-key).
# .env.sops can be committed; delete the plain .env afterwards if you like.
env-encrypt() {
  local src=${1:-.env} key=${SOPS_AGE_KEY_FILE:-$XDG_CONFIG_HOME/sops/age/keys.txt} out=$PWD/.env.sops pub tmp
  [[ -f $src ]] || { print -u2 "no $src here"; return 1 }
  [[ -f $key ]] || { print -u2 "no age key at $key: run 'make -C $ZSH_CONFIG_DIR age-key' first"; return 1 }
  pub=$(age-keygen -y "$key") && [[ -n $pub ]] || { print -u2 "env-encrypt: cannot read the public key of $key"; return 1 }
  out=${out:A}
  [[ ! -d $out ]] || { print -u2 "env-encrypt: $out is a folder"; return 1 }
  tmp=$(mktemp "$out.XXXXXX") || return 1
  # into a temporary file first: a failed or interrupted sops must not empty the existing .env.sops
  {
    sops encrypt --age "$pub" --input-type dotenv --output-type dotenv "$src" >| "$tmp" && [[ -s $tmp ]] &&
      command mv -f "$tmp" "$out" || { print -u2 "env-encrypt: failed, .env.sops not changed"; return 1 }
  } always { command rm -f "$tmp" }
  print -P "%F{cyan}›%f $src -> .env.sops (commit .env.sops; $src stays git-ignored)"
}

# env-edit: edit .env.sops decrypted in $EDITOR; it is re-encrypted on save
env-edit() {
  [[ -f .env.sops ]] || { print -u2 "no .env.sops here (env-encrypt creates it)"; return 1 }
  sops edit --input-type dotenv --output-type dotenv .env.sops
}

# leaks: scan this repo's history and working tree for secrets (values redacted)
leaks() {
  gitleaks git --redact --no-banner -v . && gitleaks dir --redact --no-banner . && print -P "%F{cyan}›%f no leaks found"
}
