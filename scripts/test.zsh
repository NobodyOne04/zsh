# Regression tests: a temporary home, fake sops/age tools, dummy values. Run with `make test`.
emulate zsh; setopt extendedglob no_clobber
repo=${0:A:h:h}
t=$(mktemp -d) && t=${t:A} || exit 1
trap 'command rm -rf $t' EXIT
export HOME=$t XDG_CONFIG_HOME=$t/config XDG_CACHE_HOME=$t/cache ZSH_CACHE_DIR=$t/cache/zsh ZSH_CONFIG_DIR=$repo
unset ZSH_SECRETS_FILE SOPS_AGE_KEY_FILE
mkdir -p $t/bin $t/project $XDG_CONFIG_HOME/sops/age $ZSH_CACHE_DIR/completions && cd $t/project || exit 1
path=($t/bin $path)
is() { [[ $2 == "$3" ]] || { print -r -- "FAIL $1"$'\n'"  want: $3"$'\n'"  got:  $2"; exit 1 } }
tool() { print -r -- $'#!/bin/sh\n'"$2" >| $t/bin/$1; chmod +x $t/bin/$1; rehash }
mode() { zmodload -F zsh/stat b:zstat; zstat -o +mode $1 | tail -c 4 }
source $repo/conf.d/60-functions.zsh

# env-encrypt: the old file survives a failure
print A=1 > .env; print old > .env.sops; print key > $XDG_CONFIG_HOME/sops/age/keys.txt
tool age-keygen 'echo age1fake'; tool sops 'echo partial; exit 1'
env-encrypt >/dev/null 2>&1; is 'env-encrypt fails' $? 1
is 'env-encrypt keeps the old file' "$(<.env.sops)" old
tool age-keygen 'exit 1'; env-encrypt >/dev/null 2>&1; is 'env-encrypt without a public key' $? 1
tool age-keygen 'echo age1fake'; tool sops 'echo new'
env-encrypt >/dev/null || exit 1; is 'env-encrypt replaces' "$(<.env.sops)" new
is 'env-encrypt leaves no temporary files' "$(print -l .env*(DN))" $'.env\n.env.sops'

mkdir sub && cd sub || exit 1; print A=1 > .env; mkdir .env.sops
env-encrypt >/dev/null 2>&1; is 'env-encrypt onto a folder' "$? $(print -l .env.sops/*(DN))" '1 '
cd .. || exit 1

# secret-add: cancelled or failed = nothing changed
s=$XDG_CONFIG_HOME/zsh/secrets.zsh
mkdir -p ${s:h}; print -n "export OTHER='x y'" > $s
print -r -- " it's a  test " | secret-add DEMO_VALUE >/dev/null || exit 1
is 'secret-add writes' "$(<$s)" "export OTHER='x y'"$'\n'"export DEMO_VALUE=' it'\''s a  test '"
is 'secret-add mode' $(mode $s) 600
is 'secret-add round trip' "$(source $s; print -r -- "$DEMO_VALUE|$OTHER")" " it's a  test |x y"
old=$(<$s)
secret-add DEMO_VALUE </dev/null >/dev/null 2>&1; is 'secret-add on ctrl-d' $? 1
is 'secret-add on ctrl-d keeps the value' "$(<$s)" "$old"
( trap '' XFSZ; ulimit -f 0; secret-add DEMO_VALUE <<<other ) >/dev/null 2>&1; is 'secret-add on a full disk' "$?|$(<$s)" "1|$old"
( trap '' XFSZ; ulimit -f 0; ZSH_SECRETS_FILE=$t/first; secret-add DEMO_VALUE <<<other ) >/dev/null 2>&1; is 'first secret on a full disk' "$? $(print $t/first*(N))" '1 '
tool mv 'exit 1'
DEMO_VALUE=before; secret-add DEMO_VALUE <<<other >/dev/null 2>&1; is 'secret-add on a write error' $? 1
is 'secret-add on a write error keeps all' "$DEMO_VALUE|$(<$s)" "before|$old"
rm $t/bin/mv; rehash
is 'secret-add leaves no temporary files' "$(print -l ${s:h}/*(DN:t))" secrets.zsh

# link: the old zshrc is protected, and stays in place if the migration fails
print -l 'export MY_TOKEN=dummy' "  export OTHER_KEY='a b'" 'alias x=y' > ~/.zshrc; chmod 644 ~/.zshrc
command mv ${s:h} $t/aside; print > ${s:h}      # a file where the folder should be
$repo/scripts/link.sh link >/dev/null 2>&1 && { print 'FAIL link succeeded'; exit 1 }
is 'failed migration keeps .zshrc' "$(head -1 ~/.zshrc)" 'export MY_TOKEN=dummy'
rm ${s:h}; mkdir ${s:h}; print 'export KEEP=1' > $s
tool mktemp 'echo /nonexistent/file'
$repo/scripts/link.sh link >/dev/null 2>&1 && { print 'FAIL link succeeded without writing'; exit 1 }
rm $t/bin/mktemp; rehash; is 'failed write keeps the secrets file' "$(<$s) $(print ${s:h}/*(DN:t))" 'export KEEP=1 secrets.zsh'
print 'export  MY_TOKEN=other' >| $s
out=$($repo/scripts/link.sh link) || exit 1
is 'values are never printed' "${out[(I)dummy]}" 0
grep -q 'grep .*"$line"' $repo/scripts/migrate-secrets.sh && { print 'FAIL a credential is in a command line'; exit 1 }
bak=(~/.zshrc.bak-*)
is 'backup' "$(mode $bak[1]) $(head -1 $bak[1])" '600 export MY_TOKEN=dummy'
is 'existing values win' "$(<$s)" "export  MY_TOKEN=other"$'\n'"export OTHER_KEY='a b'"
$repo/scripts/link.sh unlink >/dev/null || exit 1
is 'unlink restores' "$(head -1 ~/.zshrc)" 'export MY_TOKEN=dummy'
chmod 000 ~/.zshrc; (( EUID )) && $repo/scripts/link.sh link >/dev/null 2>&1 && { print 'FAIL linked over an unreadable .zshrc'; exit 1 }
print 'export L_KEY=1' > $t/target; chmod 644 $t/target; ln -s $t/target $t/link
$repo/scripts/migrate-secrets.sh $t/link >/dev/null || exit 1
is 'a symlink target is left alone' $(mode $t/target) 644

# cached inits: a failing or broken tool never replaces a good cache
eval "$(sed '/^_cached_source zoxide/,$d' $repo/conf.d/40-tools.zsh)"
c=$ZSH_CACHE_DIR/demo.zsh
tool demo 'echo V=good'; _cached_source demo demo; is 'cache' "$V" good
[[ -s $c.zwc ]] || { print 'FAIL no compiled cache'; exit 1 }
for body in 'echo V=bad; exit 1' 'echo "V=bad; if"' 'exit 0'; do
  touch -t 202001010000 $c $c.zwc; tool demo $body
  V=; _cached_source demo demo; is "cache kept after: $body" "$V" good
done
tool demo 'echo V=$$; sleep 0.2; echo W=1'
for i in 1 2 3; do ( _cached_source demo demo; [[ $W == 1 ]] || touch $t/broken ) & done; wait
V=; _cached_source demo demo; [[ $V == <-> && ! -e $t/broken ]] || { print 'FAIL parallel shells'; exit 1 }
is 'a failed publish is silent' "$(_cache_publish $t/missing/x demo 2>&1)" ''
tool half 'echo "#compdef half"; exit 1'; _cached_completion half half
tool full 'echo "#compdef full"'; _cached_completion full full; _cached_completion full full
for i in {1..50}; do [[ -s $ZSH_CACHE_DIR/completions/_full ]] && break; sleep 0.1; done; sleep 0.3
is 'completions' "$(print -l $ZSH_CACHE_DIR/completions/*~*.zwc(DN:t))" _full
is 'cache leaves no temporary files' "$(print -l $ZSH_CACHE_DIR/.new*(DN))" ''

# compinit: one full check a day, even when nothing changed
typeset -A ZINIT; ZINIT[ZCOMPDUMP_PATH]=$t/zcompdump; d=$t/zcompdump
sed "/^zinit cdreplay/,\$d" $repo/conf.d/30-completion.zsh > $t/comp.zsh
start() { zsh -f -c 'setopt extendedglob; typeset -A ZINIT; ZINIT[ZCOMPDUMP_PATH]=$1; fpath=($3 $fpath); source $2; [[ -z $4 ]] || print $+_comps[$4]' x $d $t/comp.zsh $ZSH_CACHE_DIR/completions $1; }
start; sleep 1; sum=$(cksum < $d)
touch -t 202001010000 $d; touch -t 202001010001 $d.zwc; start
is 'an old dump becomes fresh' "$(print -l $d(N.mh-1) $d.zwc(N.mh-1))" "$d"$'\n'"$d.zwc"
is 'with the same contents' "$(cksum < $d)" "$sum"
print '#compdef later' > $ZSH_CACHE_DIR/completions/_later
is 'a fresh dump is trusted' "$(start later)" 0
touch -t 202001010000 $d; is 'new completions are found' "$(start later)" 1

# age-key: success only when there is a key
export AGE=$t/age/keys.txt
key() { make -s -C $repo age-key AGE_KEY=$AGE 2>&1 }
tool age-keygen 'echo no >&2; exit 1'; out=$(key) && { print 'FAIL age-key succeeded'; exit 1 }
is 'age-key failure' "${out[(I)BACK UP]}$(print -l ${AGE:h}/*(DN))" 0
tool age-keygen 'if [ "$1" = -o ]; then echo KEY > "$2"; else echo age1fake; fi'
out=$(key) || exit 1; is 'age-key' "${${(f)out}[1]}|$(mode $AGE)" "created: $AGE|600"
tool age-keygen 'exit 1'; key >/dev/null && { print 'FAIL age-key without a public key'; exit 1 }
is 'age-key keeps the key' "$(<$AGE)" KEY
print 'ok: tests'
