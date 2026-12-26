#!/bin/sh
# Copy `export NAME=...` lines whose NAME looks like a credential
# (…KEY, …TOKEN, …SECRET, …PASSWORD, …CREDENTIALS) from an old zshrc into
# the git-ignored secrets file (mode 600). Prints names only, never values.
# The old file keeps its lines (it may be the only copy, and `make unlink` restores it), so it is
# made readable by you only.
set -eu
src=${1:?usage: migrate-secrets.sh OLD_ZSHRC}
dst=${XDG_CONFIG_HOME:-$HOME/.config}/zsh/secrets.zsh
[ -f "$src" ] || exit 0
if [ -L "$src" ]; then
    echo "  warning $src is a symlink: check who can read the file it points to"
else
    chmod go-rwx "$src"
fi

mkdir -p "$(dirname "$dst")"
touch "$dst"
chmod 600 "$dst"
# add to a copy and swap it in at the end: a full disk must not leave half a line that looks like a value
dst=$(realpath "$dst")
new=$(mktemp "$dst.XXXXXX")
trap 'rm -f "$new"' EXIT
cat "$dst" > "$new"
# a last line without a newline would swallow the first one added
[ -z "$(tail -c 1 "$new")" ] || echo >> "$new"

pattern='^[[:space:]]*export[[:space:]]+[A-Z0-9_]*(KEY|TOKEN|SECRET|PASSWORD|PASSWD|CREDENTIALS?)[A-Z0-9_]*='
# in a pipe, a read error would look like "no credentials"; 1 is no match
lines=$(grep -E "$pattern" "$src") || [ $? -eq 1 ] || { echo "cannot read $src" >&2; exit 1; }
[ -n "$lines" ] || exit 0
printf '%s\n' "$lines" | while IFS= read -r line; do
    name=$(printf '%s\n' "$line" | sed -E 's/^[[:space:]]*export[[:space:]]+([A-Z0-9_]+)=.*/\1/')
    line=$(printf '%s\n' "$line" | sed -E 's/^[[:space:]]+//')
    # the line goes through stdin: other users can read a command's arguments
    if printf '%s\n' "$line" | grep -qxF -f /dev/stdin "$new"; then
        echo "  kept    $name (already in secrets file)"
    elif grep -qE "^[[:space:]]*export[[:space:]]+$name=" "$new"; then
        echo "  kept    $name (secrets file has a different line for it; not overwritten)"
    else
        printf '%s\n' "$line" >> "$new"
        echo "  copied  $name -> $dst"
    fi
done
mv -f "$new" "$dst"
