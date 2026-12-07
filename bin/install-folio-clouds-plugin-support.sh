#!/usr/bin/env bash
# Folio Clouds: installs, updates and removes the Folio plugin of Omarchy
# Cloud (id "cloud": a Clouds section in Folio's sidebar and a Clouds view,
# listing the rclone remotes mounted right now). Folio reads its plugins when
# it starts and on F5.
#
#   install-folio-clouds-plugin-support.sh status
#       prints exactly one word, with its exit code:
#         installed      0  the plugin folder holds exactly what install
#                           puts there
#         outdated       3  the plugin folder is there but differs: a file's
#                           content or mode, a file too many or missing
#         not-installed  4  no plugin folder
#         folio-missing  5  `folio` is not on PATH (checked first)
#       When it cannot tell, it prints no word, one line on stderr (why),
#       and exits 1: the plugin folder is foreign (a symlink, not a folder,
#       or it or anything in it not owned by you: install and uninstall
#       refuse it), or the payload to compare it with is missing or damaged.
#   install-folio-clouds-plugin-support.sh install
#       installs the plugin, or updates an installed one that is outdated
#       (an up-to-date one is left as it is). Refused (exit 5) without
#       Folio; refused (exit 1, nothing changed) when the plugin folder is
#       foreign.
#   install-folio-clouds-plugin-support.sh uninstall
#       deletes the plugin folder, and only it; nothing to do when it is not
#       there. Refused (exit 1, nothing changed) when it is foreign. Works
#       without Folio.
# Any other failure: exit 1, the reason on stderr. A usage error: exit 64.
#
# The plugin folder: ${XDG_DATA_HOME:-~/.local/share}/folio/plugins/cloud,
# where Folio looks for the user's plugins (an XDG_DATA_HOME that is not an
# absolute path is ignored, as the XDG spec says).
#
# The payload (the plugin's files) is the checkout's folio-clouds-plugin/
# when this script runs from a checkout (its folder's parent holds install.sh
# and folio-clouds-plugin/manifest.json), else the copy install.sh keeps in
# ${XDG_DATA_HOME:-~/.local/share}/omarchy-cloud/folio-clouds-plugin. It may
# hold only folders and regular files (no symlinks), manifest.json included.
#
# Folio skips a plugin whose folder, manifest or commands are writable by
# anyone but their owner, or owned by someone else, so an install sets every
# mode explicitly, whatever the umask: folders and executable files 755,
# other files 644, all owned by you. It builds the new copy in a hidden
# sibling folder (.cloud.new.*: not a valid plugin id, so Folio ignores it),
# then moves it into place in one rename; an update swaps it with the old
# folder in one step (mv --exchange; where that is not supported, two
# renames), then deletes the old one. An uninstall renames the folder away
# (.cloud.del.*) before deleting it, so Folio never sees half a plugin.
set -u

PROG=install-folio-clouds-plugin-support.sh
USAGE="usage: $PROG status | install | uninstall"
ID=cloud

die() { # die <code> <message>
  echo "$PROG: $2" >&2
  exit "$1"
}

(($# == 1)) || die 64 "$USAGE"
case $1 in
  status | install | uninstall) CMD=$1 ;;
  -h | --help)
    sed -n '2,/^# Any other failure/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    exit 0
    ;;
  *) die 64 "$USAGE" ;;
esac

[[ ${HOME:-} == /* ]] || die 1 "HOME is not set to an absolute path"
DATA=$HOME/.local/share
[[ ${XDG_DATA_HOME:-} == /* ]] && DATA=$XDG_DATA_HOME
PLUGINS=$DATA/folio/plugins
PLUGIN=$PLUGINS/$ID

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd -P) || die 1 "cannot find this script's folder"
if [[ -f ${HERE%/*}/install.sh && -f ${HERE%/*}/folio-clouds-plugin/manifest.json ]]; then
  PAYLOAD=${HERE%/*}/folio-clouds-plugin
else
  PAYLOAD=$DATA/omarchy-cloud/folio-clouds-plugin
fi

folio_present() { command -v folio >/dev/null 2>&1; }

# listing <dir> <normalise>: one line per entry of dir, the dir itself as
# ".": "<type> <mode> <path>" (find's %y and %m), sorted by path. With
# normalise=1, the modes install gives: folders and executable files 755,
# other files 644.
listing() {
  local line t m p
  find "$1" -printf '%y %m %P\0' 2>/dev/null | LC_ALL=C sort -z | while IFS= read -r -d '' line; do
    t=${line%% *} line=${line#* }
    m=${line%% *} p=${line#* }
    [[ -n $p ]] || p=.
    if (($2)); then
      if [[ $t == d ]]; then
        m=755
      elif [[ $t == f ]]; then
        if ((8#$m & 8#100)); then m=755; else m=644; fi
      fi
    fi
    printf '%s %s %s\n' "$t" "$m" "$p"
  done
}

# payload_ok: the payload is a real folder holding manifest.json, and only
# folders and regular files. PAYLOAD_LIST is its normalised listing.
PAYLOAD_LIST=
payload_ok() {
  if [[ -L $PAYLOAD || ! -d $PAYLOAD || -L $PAYLOAD/manifest.json || ! -f $PAYLOAD/manifest.json ]]; then
    echo "$PROG: the plugin's files are missing from $PAYLOAD; run install.sh again" >&2
    return 1
  fi
  PAYLOAD_LIST=$(listing "$PAYLOAD" 1)
  if grep -qv '^[df] ' <<<"$PAYLOAD_LIST"; then
    echo "$PROG: $PAYLOAD holds something other than folders and regular files; run install.sh again" >&2
    return 1
  fi
}

# foreign: when the plugin folder is there but is not one an install could
# have left (a symlink, not a folder, or it or anything in it not owned by
# you), prints why and succeeds; else fails, printing nothing.
foreign() {
  local other
  [[ -e $PLUGIN || -L $PLUGIN ]] || return 1
  if [[ -L $PLUGIN ]]; then
    echo "$PLUGIN is a symlink, not left by $PROG"
  elif [[ ! -d $PLUGIN ]]; then
    echo "$PLUGIN is not a folder"
  elif [[ ! -O $PLUGIN ]]; then
    echo "$PLUGIN is not owned by you"
  else
    other=$(find "$PLUGIN" ! -uid "$EUID" -print -quit 2>/dev/null)
    [[ -n $other ]] || return 1
    echo "$other (in $PLUGIN) is not owned by you"
  fi
}

# plugin_word: prints installed, outdated or not-installed; fails (after
# saying why) when the plugin folder is foreign, or when the payload is
# unusable and there is something to compare.
plugin_word() {
  local line p why
  if [[ ! -e $PLUGIN && ! -L $PLUGIN ]]; then
    echo not-installed
    return 0
  fi
  if why=$(foreign); then
    echo "$PROG: $why; remove it yourself, then install Folio Clouds" >&2
    return 1
  fi
  payload_ok || return 1
  if [[ $(listing "$PLUGIN" 0) != "$PAYLOAD_LIST" ]]; then
    echo outdated
    return 0
  fi
  while IFS= read -r line; do
    [[ $line == 'f '* ]] || continue
    p=${line#f * }
    if ! cmp -s -- "$PAYLOAD/$p" "$PLUGIN/$p"; then
      echo outdated
      return 0
    fi
  done <<<"$PAYLOAD_LIST"
  echo installed
}

# refuse_foreign <doing>: stops (exit 1) when the plugin folder is foreign.
refuse_foreign() {
  local why
  why=$(foreign) || return 0
  die 1 "$why; not $1 (remove it yourself)"
}

# make_dir <dir>: a missing folder is made 755 (whatever the umask; missing
# folders above it as mkdir -p makes them); an existing one is left as it is.
make_dir() {
  [[ -d $1 ]] && return 0
  mkdir -p -- "${1%/*}" 2>/dev/null
  mkdir -m 755 -- "$1" 2>/dev/null || [[ -d $1 ]]
}

TMP=
cleanup() { [[ -n $TMP ]] && rm -rf -- "$TMP"; }
trap cleanup EXIT

do_status() {
  local word
  if ! folio_present; then
    echo folio-missing
    exit 5
  fi
  word=$(plugin_word) || exit 1
  echo "$word"
  case $word in
    installed) exit 0 ;;
    outdated) exit 3 ;;
    *) exit 4 ;;
  esac
}

do_install() {
  local word line t m p old
  folio_present || die 5 "Folio is not installed (no folio on PATH); Folio Clouds is a Folio plugin"
  refuse_foreign installing
  payload_ok || exit 1
  word=$(plugin_word) || exit 1
  if [[ $word == installed ]]; then
    echo "Folio Clouds is installed and up to date in $PLUGIN"
    return 0
  fi
  for p in "$DATA" "$DATA/folio" "$PLUGINS"; do
    make_dir "$p" || die 1 "cannot create the folder $p"
  done
  TMP=$(mktemp -d -- "$PLUGINS/.$ID.new.XXXXXX") || die 1 "cannot create a temporary folder in $PLUGINS"
  cp -R -- "$PAYLOAD/." "$TMP/" || die 1 "cannot copy $PAYLOAD to $TMP"
  # The modes from the payload's listing, the folder itself included (".").
  while IFS=' ' read -r t m p; do
    chmod "$m" -- "$TMP/$p" || die 1 "cannot set the mode of $TMP/$p"
  done <<<"$PAYLOAD_LIST"
  if [[ $(listing "$TMP" 0) != "$PAYLOAD_LIST" ]]; then
    die 1 "the copy in $TMP does not match $PAYLOAD; nothing was changed"
  fi
  if [[ -d $PLUGIN ]]; then
    if mv --exchange -T -- "$TMP" "$PLUGIN" 2>/dev/null; then
      : # TMP now holds the old folder: removed on exit
    else
      old=$(mktemp -d -- "$PLUGINS/.$ID.old.XXXXXX") || die 1 "cannot create a temporary folder in $PLUGINS"
      if ! mv -T -- "$PLUGIN" "$old/$ID"; then
        rmdir -- "$old"
        die 1 "cannot move the old $PLUGIN aside; nothing was changed"
      fi
      if ! mv -T -- "$TMP" "$PLUGIN"; then
        if mv -T -- "$old/$ID" "$PLUGIN"; then
          rmdir -- "$old"
          die 1 "cannot move the new copy into $PLUGIN; the old one was put back"
        fi
        die 1 "cannot move the new copy into $PLUGIN, nor put the old one back: Folio has no Clouds plugin now; the old one is in $old/$ID (move it back to $PLUGIN, or run install again)"
      fi
      TMP=$old
    fi
    echo "Folio Clouds updated in $PLUGIN; press F5 in Folio to load it"
  else
    mv -T -- "$TMP" "$PLUGIN" || die 1 "cannot move the new copy into $PLUGIN"
    TMP=
    echo "Folio Clouds installed in $PLUGIN; press F5 in Folio to show the Clouds section"
  fi
}

do_uninstall() {
  if [[ ! -e $PLUGIN && ! -L $PLUGIN ]]; then
    echo "Folio Clouds is not installed (no $PLUGIN)"
    return 0
  fi
  refuse_foreign removing
  TMP=$(mktemp -d -- "$PLUGINS/.$ID.del.XXXXXX") || die 1 "cannot create a temporary folder in $PLUGINS"
  mv -T -- "$PLUGIN" "$TMP/$ID" || die 1 "cannot remove $PLUGIN"
  rm -rf -- "$TMP" || die 1 "$PLUGIN was taken out of Folio's reach but not fully deleted: remove $TMP"
  TMP=
  echo "Folio Clouds removed from $PLUGIN; press F5 in Folio to drop the Clouds section"
}

case $CMD in
  status) do_status ;;
  install) do_install ;;
  uninstall) do_uninstall ;;
esac
