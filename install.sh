#!/usr/bin/env bash
#
# install.sh - install these dotfiles, with backups of whatever they replace.
#
# Every install takes a timestamped backup of the files it is about to
# overwrite (disable with --no-backup), and `--restore` puts a backup back.
#
# Run `./install.sh --help` for usage.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
BACKUP_ROOT="${DOTFILES_BACKUP_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles-backups}"

COMMAND="install"
RESTORE_ID=""
GROUP_SEL="all"
BACKUP=1
DRY_RUN=0
MERGE=0
ASSUME_YES=0

# --------------------------------------------------------------------------
# What gets installed where.
#
# "home" group: entries of the form "<source relative to repo>|<target>".
# "kde" group:  every entry of kde/ lands at $CONFIG_HOME/<same name>.
# --------------------------------------------------------------------------

HOME_ENTRIES=(
  ".bashrc|$HOME/.bashrc"
  ".vimrc|$HOME/.vimrc"
  ".tmux.conf|$HOME/.tmux.conf"
  ".Xmodmap|$HOME/.Xmodmap"
  ".smw_powerup.wav|$HOME/bin/smw_powerup.wav"
  ".smw_death.wav|$HOME/bin/smw_death.wav"
)

KDE_ENTRIES=(
  baloofileinformationrc
  dolphinrc
  krunnerrc
  kwinrc
  kwinrulesrc
  starship.toml
  btop
  cava
  fastfetch
  fish
  kitty
  neofetch
  nvim
  panel-colorizer
)

usage() {
  cat <<'EOF'
Usage:
  ./install.sh [options]              install dotfiles (backs up first)
  ./install.sh --restore [ID]         restore a backup (default: latest)
  ./install.sh --list-backups         show available backups

Options:
  -g, --group GROUP   what to install: home, kde, or all (default: all)
                        home - shell/editor dotfiles into $HOME
                        kde  - KDE/desktop configs into $XDG_CONFIG_HOME
      --no-backup     do not back up replaced files (backups are ON by default)
      --merge         merge directories into existing ones instead of
                      replacing them wholesale
  -n, --dry-run       print what would happen, change nothing
  -y, --yes           do not prompt for confirmation
      --backup-dir D  where backups live
                      (default: ${XDG_DATA_HOME:-~/.local/share}/dotfiles-backups)
  -h, --help          this text

Examples:
  ./install.sh -n                     # preview a full install
  ./install.sh -g kde                 # just the KDE configs
  ./install.sh --restore              # undo the most recent install
  ./install.sh --restore 20260812-030405
EOF
}

log()  { printf '%s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }
run()  { if [ "$DRY_RUN" -eq 1 ]; then printf '  would: %s\n' "$*"; else "$@"; fi; }

# --------------------------------------------------------------------------
# Argument parsing
# --------------------------------------------------------------------------

while [ $# -gt 0 ]; do
  case "$1" in
    --restore)
      COMMAND="restore"
      if [ $# -gt 1 ] && [ "${2#-}" = "$2" ]; then RESTORE_ID="$2"; shift; fi
      ;;
    --list-backups) COMMAND="list" ;;
    -g|--group)
      [ $# -ge 2 ] || die "--group needs a value"
      GROUP_SEL="$2"; shift ;;
    --no-backup)  BACKUP=0 ;;
    --merge)      MERGE=1 ;;
    -n|--dry-run) DRY_RUN=1 ;;
    -y|--yes)     ASSUME_YES=1 ;;
    --backup-dir)
      [ $# -ge 2 ] || die "--backup-dir needs a value"
      BACKUP_ROOT="$2"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown argument: $1 (try --help)" ;;
  esac
  shift
done

case "$GROUP_SEL" in
  home|kde|all) ;;
  *) die "unknown group: $GROUP_SEL (expected home, kde, or all)" ;;
esac

# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------

# Guard against a malformed manifest or entry ever pointing rm -rf somewhere
# outside the home directory.
assert_under_home() {
  case "$1" in
    "$HOME"/*) ;;
    *) die "refusing to touch '$1': outside \$HOME" ;;
  esac
}

# Emit "<source>|<target>" pairs for the selected groups.
selected_entries() {
  if [ "$GROUP_SEL" = "home" ] || [ "$GROUP_SEL" = "all" ]; then
    printf '%s\n' "${HOME_ENTRIES[@]}"
  fi
  if [ "$GROUP_SEL" = "kde" ] || [ "$GROUP_SEL" = "all" ]; then
    local name
    for name in "${KDE_ENTRIES[@]}"; do
      printf '%s\n' "kde/$name|$CONFIG_HOME/$name"
    done
  fi
}

# --------------------------------------------------------------------------
# list
# --------------------------------------------------------------------------

list_backups() {
  if [ ! -d "$BACKUP_ROOT" ]; then
    log "no backups in $BACKUP_ROOT"
    return 0
  fi
  local found=0 dir id count
  for dir in "$BACKUP_ROOT"/*/; do
    [ -f "${dir}manifest.tsv" ] || continue
    found=1
    id="$(basename "$dir")"
    count="$(wc -l < "${dir}manifest.tsv" | tr -d ' ')"
    printf '%-20s %s entries\n' "$id" "$count"
  done
  [ "$found" -eq 1 ] || log "no backups in $BACKUP_ROOT"
}

# --------------------------------------------------------------------------
# install
# --------------------------------------------------------------------------

do_install() {
  local pairs=() line src target missing=()
  while IFS= read -r line; do pairs+=("$line"); done < <(selected_entries)

  for line in "${pairs[@]}"; do
    src="$REPO_DIR/${line%%|*}"
    [ -e "$src" ] || missing+=("${line%%|*}")
  done
  [ ${#missing[@]} -eq 0 ] || die "missing from the repo: ${missing[*]}"

  log "Installing group '$GROUP_SEL' from $REPO_DIR"
  log ""
  for line in "${pairs[@]}"; do
    target="${line#*|}"
    if [ -e "$target" ] || [ -L "$target" ]; then
      log "  replace  $target"
    else
      log "  create   $target"
    fi
  done
  log ""

  if [ "$BACKUP" -eq 1 ]; then
    log "Backups: $BACKUP_ROOT"
  else
    warn "backups disabled (--no-backup): replaced files are gone for good"
  fi

  if [ "$DRY_RUN" -eq 0 ] && [ "$ASSUME_YES" -eq 0 ]; then
    printf 'Proceed? [y/N] '
    local reply
    read -r reply || reply=""
    case "$reply" in
      [yY]|[yY][eE][sS]) ;;
      *) log "aborted"; exit 1 ;;
    esac
  fi

  local backup_dir="" manifest="" stamp
  if [ "$BACKUP" -eq 1 ]; then
    stamp="$(date +%Y%m%d-%H%M%S)"
    backup_dir="$BACKUP_ROOT/$stamp"
    manifest="$backup_dir/manifest.tsv"
    if [ "$DRY_RUN" -eq 0 ]; then
      mkdir -p "$backup_dir/files"
      : > "$manifest"
      {
        printf 'date\t%s\n' "$(date -Is 2>/dev/null || date)"
        printf 'host\t%s\n' "$(hostname 2>/dev/null || echo unknown)"
        printf 'group\t%s\n' "$GROUP_SEL"
        printf 'repo\t%s\n' "$REPO_DIR"
        printf 'commit\t%s\n' \
          "$(git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null || echo unknown)"
      } > "$backup_dir/meta.txt"
    else
      log ""
      log "  would create backup $backup_dir"
    fi
  fi

  log ""
  for line in "${pairs[@]}"; do
    src="$REPO_DIR/${line%%|*}"
    target="${line#*|}"
    assert_under_home "$target"
    install_one "$src" "$target" "$backup_dir" "$manifest"
  done

  log ""
  post_install
  log ""
  if [ "$DRY_RUN" -eq 1 ]; then
    log "Dry run: nothing changed."
  else
    log "Done."
    if [ "$BACKUP" -eq 1 ]; then
      log "Backup: $backup_dir"
      log "Undo:   $0 --restore $stamp"
    fi
  fi
}

# install_one <src> <target> <backup_dir> <manifest>
install_one() {
  local src="$1" target="$2" backup_dir="$3" manifest="$4"
  local rel="${target#/}"

  if [ "$BACKUP" -eq 1 ]; then
    if [ -e "$target" ] || [ -L "$target" ]; then
      if [ "$DRY_RUN" -eq 1 ]; then
        log "  backup   $target"
      else
        mkdir -p "$backup_dir/files/$(dirname "$rel")"
        cp -a "$target" "$backup_dir/files/$rel"
        printf 'PRESENT\t%s\t%s\n' "$target" "files/$rel" >> "$manifest"
      fi
    elif [ "$DRY_RUN" -eq 0 ]; then
      # Nothing there now; record that so a restore can remove what we add.
      printf 'ABSENT\t%s\t-\n' "$target" >> "$manifest"
    fi
  fi

  run mkdir -p "$(dirname "$target")"
  if [ -d "$src" ] && [ "$MERGE" -eq 1 ]; then
    run mkdir -p "$target"
    run cp -a "$src/." "$target/"
  else
    run rm -rf "$target"
    run cp -a "$src" "$target"
  fi
  [ "$DRY_RUN" -eq 1 ] || log "  ok       $target"
}

# Fix ups that only make sense against the installed copy.
post_install() {
  case "$GROUP_SEL" in kde|all) ;; *) return 0 ;; esac

  # Upstream hardcodes the original author's home directory for the fastfetch
  # logo; point it at this machine's instead.
  local ff="$CONFIG_HOME/fastfetch/config.jsonc"
  if [ "$DRY_RUN" -eq 1 ]; then
    log "  would rewrite the fastfetch logo path in $ff (if it hardcodes one)"
    return 0
  fi
  if [ -f "$ff" ] && grep -q '/home/aditya/.config/fastfetch/' "$ff"; then
    sed -i "s#/home/aditya/.config/fastfetch/#$CONFIG_HOME/fastfetch/#g" "$ff"
    log "  fixed    fastfetch logo path in $ff"
  fi
}

# --------------------------------------------------------------------------
# restore
# --------------------------------------------------------------------------

do_restore() {
  [ -d "$BACKUP_ROOT" ] || die "no backup directory at $BACKUP_ROOT"

  local id="$RESTORE_ID"
  if [ -z "$id" ] || [ "$id" = "latest" ]; then
    id="$(ls -1 "$BACKUP_ROOT" 2>/dev/null | sort | tail -n 1)"
    [ -n "$id" ] || die "no backups found in $BACKUP_ROOT"
  fi

  local backup_dir="$BACKUP_ROOT/$id"
  local manifest="$backup_dir/manifest.tsv"
  [ -f "$manifest" ] || die "no manifest at $manifest"

  log "Restoring backup $id"
  [ -f "$backup_dir/meta.txt" ] && sed 's/^/  /' "$backup_dir/meta.txt"
  log ""

  if [ "$DRY_RUN" -eq 0 ] && [ "$ASSUME_YES" -eq 0 ]; then
    printf 'This overwrites the current files with that backup. Proceed? [y/N] '
    local reply
    read -r reply || reply=""
    case "$reply" in
      [yY]|[yY][eE][sS]) ;;
      *) log "aborted"; exit 1 ;;
    esac
  fi

  local status target rel saved
  while IFS=$'\t' read -r status target rel; do
    [ -n "${status:-}" ] || continue
    assert_under_home "$target"
    case "$status" in
      PRESENT)
        saved="$backup_dir/$rel"
        if [ ! -e "$saved" ] && [ ! -L "$saved" ]; then
          warn "backup content missing for $target, skipping"
          continue
        fi
        run rm -rf "$target"
        run mkdir -p "$(dirname "$target")"
        run cp -a "$saved" "$target"
        log "  restored $target"
        ;;
      ABSENT)
        if [ -e "$target" ] || [ -L "$target" ]; then
          run rm -rf "$target"
          log "  removed  $target"
          # If installing created the parent (e.g. ~/bin), drop it again -
          # rmdir refuses to touch it once anything else lives there.
          local parent
          parent="$(dirname "$target")"
          if [ "$parent" != "$HOME" ] && [ "$DRY_RUN" -eq 0 ]; then
            rmdir "$parent" 2>/dev/null || true
          fi
        else
          log "  absent   $target"
        fi
        ;;
      *) warn "unrecognized manifest line for '$target' ($status)" ;;
    esac
  done < "$manifest"

  log ""
  if [ "$DRY_RUN" -eq 1 ]; then
    log "Dry run: nothing changed."
  else
    log "Restored from $backup_dir"
  fi
}

# --------------------------------------------------------------------------

case "$COMMAND" in
  install) do_install ;;
  restore) do_restore ;;
  list)    list_backups ;;
esac
