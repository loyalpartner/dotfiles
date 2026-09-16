#!/usr/bin/env bash
# Focus the sway window hosting the given tmux pane, then bring that pane to
# the front inside tmux. Click-to-focus target for the Claude Code Stop-hook
# desktop notification (see on-stop-notify.sh).
#
# Takes a pane id (%N), not a session name: switching to a session alone lands
# on whichever window was last active there, which is rarely the one Claude
# ran in.
set -u

die() { echo "[$(date '+%F %T')] tmux-focus($1): $2" >&2; exit 0; }

pane="$1"

session=$(tmux display-message -p -t "$pane" '#{session_name}' 2>/dev/null || true)
[ -n "$session" ] || die "$pane" "pane no longer exists"

client_tty=$(tmux list-clients -t "$session" -F '#{client_tty}' 2>/dev/null | head -n1)
[ -n "$client_tty" ] || die "$pane" "session '$session' has no attached client"

# The tmux client's controlling tty is the terminal emulator's real pty
# (distinct from the per-pane ptys tmux allocates internally), so the process
# on that tty is where the climb toward the sway-managed window starts.
pid=$(ps -eo pid=,tty= | awk -v t="${client_tty#/dev/}" '$2==t {print $1; exit}')
while [ -n "$pid" ] && [ "$pid" != "1" ]; do
  con_id=$(swaymsg -t get_tree 2>/dev/null | jq -r --argjson pid "$pid" '.. | objects | select(.pid? == $pid) | .id' | head -n1)
  if [ -n "$con_id" ]; then
    swaymsg "[con_id=$con_id] focus" >/dev/null 2>&1
    break
  fi
  pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
done
[ -n "$pid" ] && [ "$pid" != "1" ] || echo "[$(date '+%F %T')] tmux-focus($pane): no sway window found for $client_tty; switching tmux only" >&2

# All three: switch-client alone lands on the session's last-active window.
tmux switch-client -c "$client_tty" -t "$session" 2>/dev/null
tmux select-window -t "$pane" 2>/dev/null
tmux select-pane -t "$pane" 2>/dev/null
