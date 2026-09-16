#!/usr/bin/env bash
# Focus the sway window hosting the given tmux pane, then bring that pane to
# the front inside tmux. Click-to-focus target for the Claude Code Stop-hook
# desktop notification (see on-stop-notify.sh).
#
# Takes a pane id (%N), not a session name: switching to a session alone lands
# on whichever window was last active there, which is rarely the one Claude
# ran in. Second arg is the tty of the terminal that was showing that pane when
# the notification fired.
set -u

pane="$1"
origin_tty="${2-}"
warn() { echo "[$(date '+%F %T')] tmux-focus($pane): $*" >&2; }

tree=$(swaymsg -t get_tree 2>/dev/null || true)

# Climb from a tty's process up to the sway-managed terminal window. A tmux
# client's controlling tty is the emulator's real pty, distinct from the
# per-pane ptys tmux allocates internally.
con_id_for_tty() {
    local pid id
    pid=$(ps -eo pid=,tty= | awk -v t="${1#/dev/}" '$2==t {print $1; exit}')
    while [ -n "$pid" ] && [ "$pid" != "1" ]; do
        id=$(printf '%s' "$tree" | jq -r --argjson pid "$pid" '.. | objects | select(.pid? == $pid) | .id' 2>/dev/null | head -n1)
        [ -n "$id" ] && { printf '%s' "$id"; return 0; }
        pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
    done
    return 1
}

session=$(tmux display-message -p -t "$pane" '#{session_name}' 2>/dev/null || true)
[ -n "$session" ] || { warn "pane no longer exists"; exit 0; }

# A client already on the target session is the least disruptive choice.
client_tty=$(tmux list-clients -t "$session" -F '#{client_tty}' 2>/dev/null | head -n1)

# None means the session went detached: that terminal was switched to another
# session. Send the originating terminal back rather than giving up, so no
# unrelated window gets hijacked.
if [ -z "$client_tty" ]; then
    if [ -n "$origin_tty" ] && tmux list-clients -F '#{client_tty}' 2>/dev/null | grep -qxF "$origin_tty"; then
        client_tty=$origin_tty
    else
        client_tty=$(tmux list-clients -F '#{client_tty}' 2>/dev/null | head -n1)
    fi
    [ -n "$client_tty" ] || { warn "no tmux client attached anywhere"; exit 0; }
fi

if con_id=$(con_id_for_tty "$client_tty"); then
    swaymsg "[con_id=$con_id] focus" >/dev/null 2>&1
else
    warn "no sway window found for $client_tty; switching tmux only"
fi

# All three: switch-client alone lands on the session's last-active window.
tmux switch-client -c "$client_tty" -t "$session" 2>/dev/null
tmux select-window -t "$pane" 2>/dev/null
tmux select-pane -t "$pane" 2>/dev/null
