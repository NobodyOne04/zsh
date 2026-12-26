# Changelog

## Unreleased

### Added
- ADRs in `docs/adr`: the seven decisions this config is built on
- eza theme: ADR files (`.adr`) get a green gavel icon, as in nvim
- CI runs `make lint` (syntax of every file) on every PR
- `CLAUDE.md`: how to work on this repo with Claude Code

### Changed
- zinit and its plugins live in `/opt/archminimal/plugins/zinit` (`$ARCHMINIMAL_PLUGINS`), outside home; machines without `/opt/archminimal` keep `~/.local/share/zinit`
- Apache-2.0 license: LICENSE file, linked from the README

### Fixed
- `reload` keeps Ghostty's shell integration (command marks, folder tracking, `ssh` / `sudo` wrappers)
- `env-encrypt` and `secret-add` write to a temporary file first: a failed `sops`, a full disk or Ctrl-D no longer empties what was there
- `make link` makes the old `~/.zshrc` readable by you only before backing it up, and leaves it in place if copying its credentials fails; it says "copied", as the backup keeps them
- Completion's daily check runs once a day again, not in every shell once the dump is a day old
- A tool whose `init` fails no longer replaces its working cache; shells starting together don't share a temporary file
- `make age-key` fails when no key was made, instead of printing "created"
- `make test`: regression tests for the above, also in CI
- `gwip` no longer skips the gitleaks secret scan
- `dprune` asks before pruning and keeps volumes; `dprune-all` is the full wipe, also asking
- `gbclean` also offers to delete branches that were squash-merged on GitHub

### Changed
- ADRs rewritten in the new template (purpose, technical details, technologies and alternatives), with the implementation details
- atuin's session id is made in zsh instead of running `atuin uuid` on every start (~10 ms faster)

### Removed
- `clip`: same as `cbc` / `cbp`, which also cover X11
