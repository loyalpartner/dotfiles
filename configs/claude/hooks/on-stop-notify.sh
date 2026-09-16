#!/usr/bin/env bash
# Claude Code Stop hook: desktop notification when a turn finishes, with a
# click action that focuses the sway window + tmux session this came from.
set -u

# Only failures land here; the click handler runs detached, so without a log
# a broken focus has no way to report itself.
LOG=/tmp/claude-notify-focus.log

sid=$(jq -r '.session_id // empty' 2>/dev/null)
cwd_name=$(basename "$PWD")

# Identify the exact pane, not just the session: switch-client -t <session>
# lands on whichever window was last active there, which is usually NOT the
# one Claude is running in. Pane ids (%N) are globally unique and stable.
tmux_pane=""
tmux_label=""
tmux_client=""
tmux_name=""
if [ -n "${TMUX-}" ]; then
  tmux_pane=${TMUX_PANE:-$(tmux display-message -p '#{pane_id}' 2>/dev/null || true)}
  tmux_label=$(tmux display-message -p '#{session_name}:#{window_index}' 2>/dev/null || true)
  # Which terminal was showing this pane right now. If the user switches that
  # terminal to another session before clicking, the session goes detached and
  # there is no way to infer the origin afterwards - focus at click time is a
  # bad guess, since the click usually happens from some other window.
  tmux_client=$(tmux display-message -p '#{client_tty}' 2>/dev/null || true)
  # The session name Claude sets (what /rename writes), reaching tmux as the
  # pane title. Terminals default that title to the hostname and Claude's own
  # default is generic, so neither counts as a name worth showing.
  tmux_name=$(tmux display-message -p '#{pane_title}' 2>/dev/null || true)
  # Drop the leading activity marker Claude prefixes, whatever glyph it uses.
  [[ $tmux_name =~ ^[^[:alnum:][:space:]][[:space:]](.+)$ ]] && tmux_name=${BASH_REMATCH[1]}
  case "$tmux_name" in
    "$(uname -n)" | "Claude Code" | claude | zsh | bash | "") tmux_name="" ;;
  esac
fi

# Session name leads - it is the one part the user chose. The uuid is dropped:
# unreadable, and the pane id already identifies the session for the click.
title="Claude 完成任务${tmux_name:+ · $tmux_name}"
body="${tmux_label:+$tmux_label · }$cwd_name"

# BEL to the controlling terminal: lets tmux flag the window (monitor-bell)
# even if the user isn't looking at this pane right now.
{ printf '\a' > /dev/tty; } 2>/dev/null || true

# notify-send -w blocks until the notification is dismissed/clicked, so run
# the whole thing fully detached (setsid + disown) - the hook itself must
# return well within its timeout.
setsid bash -c '
  action=$(notify-send -w -A default="切换过去" -a "Claude Code" -i dialog-information "$1" "$2")
  [ "$action" = "default" ] && [ -n "$3" ] && "$4" "$3" "$5"
' _ "$title" "$body" "$tmux_pane" "$HOME/.claude/hooks/tmux-focus.sh" "$tmux_client" \
  < /dev/null >> "$LOG" 2>&1 &
disown
