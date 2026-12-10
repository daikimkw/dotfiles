#!/usr/bin/env bash
# Move a herdr pane next to a pane in another tab or workspace.
#
# herdr has `pane move` but no keybinding or menu for it, and keybindings cannot
# depend on state, so this script branches on a "mark" itself. Runs as a
# background shell command (no UI); HERDR_ACTIVE_PANE_ID is the focused pane.
#
#   move-pane.sh mark              Mark the focused pane (or unmark it).
#   move-pane.sh place <dir>       dir = left|down|up|right.
#                                  With a mark: move the marked pane to that side
#                                  of the focused pane, then clear the mark.
#                                  Without a mark: swap the focused pane with its
#                                  neighbor in that direction (herdr's own swap).
#   move-pane.sh status            Print the mark for the tab bar ("" if none).
#
# `pane move` only splits right or down; left/up are a right/down move followed
# by a same-tab swap with the destination.

set -euo pipefail

# Custom commands run under /bin/sh -lc, which may not load the zsh PATH.
PATH=/opt/homebrew/bin:/usr/local/bin:$PATH

HERDR=${HERDR_BIN_PATH:-herdr}
STATE_DIR=${XDG_STATE_HOME:-$HOME/.local/state}/herdr
MARK_FILE=$STATE_DIR/move-mark
MARK_SUFFIX=" ◆"

h() { "$HERDR" "$@"; }

die() {
  h notification show "move-pane" --body "$*" --sound none >/dev/null 2>&1 || true
  echo "move-pane: $*" >&2
  exit 1
}

exists() { h pane get "$1" 2>/dev/null | jq -e '.result.pane' >/dev/null; }
tab_of() { h pane get "$1" | jq -r '.result.pane.tab_id'; }
label_of() { h pane get "$1" | jq -r '.result.pane.label // ""'; }

current_pane() {
  echo "${HERDR_ACTIVE_PANE_ID:-$(h pane list | jq -r '.result.panes[] | select(.focused) | .pane_id' | head -n1)}"
}

# Current mark, or "" (a mark whose pane has closed is dropped).
read_mark() {
  local m
  m=$([[ -f $MARK_FILE ]] && cat "$MARK_FILE" || true)
  if [[ -n $m ]] && ! exists "$m"; then
    rm -f "$MARK_FILE"
    m=""
  fi
  echo "$m"
}

set_mark_label() {
  local id=$1 on=$2 label
  label=$(label_of "$id") || return 0
  if [[ $on == 1 ]]; then
    [[ $label == *"$MARK_SUFFIX" ]] || h pane rename "$id" "$label$MARK_SUFFIX" >/dev/null
  else
    [[ $label == *"$MARK_SUFFIX" ]] && h pane rename "$id" "${label%"$MARK_SUFFIX"}" >/dev/null
  fi
  return 0
}

clear_mark() {
  rm -f "$MARK_FILE"
  exists "$1" && set_mark_label "$1" 0
  return 0
}

cmd_mark() {
  local cur mark
  cur=$(current_pane)
  [[ -n $cur ]] || die "no focused pane"
  mark=$(read_mark)
  if [[ $mark == "$cur" ]]; then
    clear_mark "$cur"
    return
  fi
  [[ -n $mark ]] && clear_mark "$mark"
  mkdir -p "$STATE_DIR"
  echo "$cur" >"$MARK_FILE"
  set_mark_label "$cur" 1
}

# Move SRC to DIR (left/down/up/right) of DST, which is in another tab.
move_next_to() {
  local src=$1 dst=$2 dir=$3 split out new
  case $dir in
    left | right) split=right ;;
    up | down) split=down ;;
  esac

  out=$(h pane move "$src" --tab "$(tab_of "$dst")" --split "$split" --target-pane "$dst" --focus)
  [[ $(jq -r '.result.move_result.changed' <<<"$out") == true ]] ||
    die "move refused: $(jq -r '.result.move_result.reason // .error.message // "unknown"' <<<"$out")"
  new=$(jq -r '.result.move_result.pane.pane_id' <<<"$out")

  # Now in the same tab: swapping puts SRC on the left/top side of DST.
  if [[ $dir == left || $dir == up ]]; then
    h pane swap --source-pane "$new" --target-pane "$dst" >/dev/null
  fi

  # A cross-workspace move changes the pane id; keep the .zshrc convention
  # "label == pane id".
  if [[ $new != "$src" && $(label_of "$new") == "$src" ]]; then
    h pane rename "$new" "$new" >/dev/null
  fi
}

cmd_place() {
  local dir=$1 cur mark
  case $dir in left | down | up | right) ;; *) die "bad direction: $dir" ;; esac
  cur=$(current_pane)
  [[ -n $cur ]] || die "no focused pane"
  mark=$(read_mark)

  if [[ -z $mark || $mark == "$cur" ]]; then
    h pane swap --direction "$dir" --pane "$cur" >/dev/null
    return
  fi
  if [[ $(tab_of "$mark") == "$(tab_of "$cur")" ]]; then
    die "same tab: use right-click > Swap with focused pane (mark kept)"
  fi

  clear_mark "$mark"
  move_next_to "$mark" "$cur" "$dir"
}

cmd_status() {
  local m
  m=$([[ -f $MARK_FILE ]] && cat "$MARK_FILE" || true)
  [[ -n $m ]] && echo "◆ move $m"
  return 0
}

case ${1:-} in
  mark) cmd_mark ;;
  place) cmd_place "${2:-}" ;;
  status) cmd_status ;;
  *)
    sed -n '2,17p' "$0" >&2
    exit 2
    ;;
esac
