#!/bin/sh

DB_PATH="$HOME/.local/state/wacli/accounts/GAME/wacli.db"
SEND_SCRIPT="$HOME/.scripts/wa-send.sh"
PIDFILE="/tmp/wa-notify.pid"
POPUP_SESSION="wa-popups"

# daemon
if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
    echo "wa-notify is already running."
    exit 1
fi
echo $$ >"$PIDFILE"
trap 'rm -f "$PIDFILE"; kill 0' EXIT INT TERM

# sync
wacli sync --follow --max-messages 250000 --max-db-size 2GB >/dev/null 2>&1 &
SYNC_PID=$!

# boot
while [ ! -f "$DB_PATH" ]; do
    sleep 1
done

# latest
LAST_ROWID=$(sqlite3 "file:${DB_PATH}?mode=ro" \
    "SELECT COALESCE(MAX(rowid), 0) FROM messages;" 2>/dev/null)
LAST_ROWID="${LAST_ROWID:-0}"

open_chat_popup() {
    TARGET_JID="$1"
    CHAT_TITLE="$2"

    TMUX_CLIENT=$(tmux list-clients -F '#{client_tty}' 2>/dev/null | head -n 1)

    if [ "$TMUX_CLIENT" != "" ]; then
        i3-msg '[class="URxvt"] focus' >/dev/null 2>&1

        if tmux has-session -t "$POPUP_SESSION" 2>/dev/null; then
            # Check if a tab for this contact already exists (exact window name match)
            EXISTING_WIN=$(tmux list-windows -t "$POPUP_SESSION" -F '#{window_index}|#{window_name}' 2>/dev/null |
            awk -F'|' -v name="$CHAT_TITLE" '$2 == name {print $1; exit}')

            if [ "$EXISTING_WIN" != "" ]; then
                # Switch to existing tab instead of opening a duplicate
                tmux select-window -t "$POPUP_SESSION:$EXISTING_WIN"
            else
                # Open a new tab for this contact
                tmux new-window -t "$POPUP_SESSION:" -n "$CHAT_TITLE" \
                    "sh -c '\"\$1\" --popup \"\$2\"' _ \"$SEND_SCRIPT\" \"$TARGET_JID\""
            fi
        else
            # Create the popup session with the first chat tab
            tmux new-session -d -s "$POPUP_SESSION" -n "$CHAT_TITLE" \
                "sh -c '\"\$1\" --popup \"\$2\"' _ \"$SEND_SCRIPT\" \"$TARGET_JID\""
            tmux set-option -t "$POPUP_SESSION" status-position top
        fi

        # Open the popup if it is not already visible
        tmux display-popup \
            -c "$TMUX_CLIENT" \
            -w 65% \
            -h 55% \
            -b rounded \
            -T " WhatsApp Chats " \
            -E "tmux attach-session -t $POPUP_SESSION" 2>/dev/null || true
    else
        # scratch
        urxvtc -name "wa-msg" -e "$SEND_SCRIPT" --popup "$TARGET_JID" &
    fi
}

while kill -0 "$SYNC_PID" 2>/dev/null; do
    # message
    NEW_MSGS=$(sqlite3 -separator '|' "file:${DB_PATH}?mode=ro" \
        "SELECT
            rowid,
            chat_jid,
            COALESCE(NULLIF(chat_name, ''), NULLIF(sender_name, ''), chat_jid),
            COALESCE(NULLIF(sender_name, ''), ''),
            REPLACE(REPLACE(COALESCE(
                NULLIF(display_text, ''),
                NULLIF(text, ''),
                NULLIF(media_caption, ''),
                CASE WHEN media_type != '' THEN '[' || media_type || ']' ELSE '[Attachment]' END
            ), CHAR(13), ' '), CHAR(10), ' ')
         FROM messages
         WHERE rowid > $LAST_ROWID
           AND from_me = 0
           AND deleted_at IS NULL
           AND revoked = 0
         ORDER BY rowid ASC;" 2>/dev/null)

        if [ "$NEW_MSGS" != "" ]; then
            printf '%s\n' "$NEW_MSGS" | while IFS='|' read -r _ JID CHAT_NAME SENDER_NAME BODY; do
                CLEAN_CHAT=$(printf '%s' "$CHAT_NAME" | sed 's/@.*//')

                case "$JID" in
                    *@g.us)
                        [ "$SENDER_NAME" != "" ] && BODY="$SENDER_NAME: $BODY"
                        ;;
                esac

                # background
                (
                    ACTION=$(notify-send \
                            -a "WhatsApp" \
                            -u normal \
                            --action="default=Reply" \
                            "WhatsApp: $CLEAN_CHAT" \
                        "$BODY")

                    if [ "$ACTION" = "default" ]; then
                        open_chat_popup "$JID" "$CLEAN_CHAT"
                    fi
                ) >/dev/null 2>&1 &
            done

            # advance
            LAST_ROWID=$(printf '%s\n' "$NEW_MSGS" | tail -n 1 | cut -d'|' -f1)
        fi

        # watch
        inotifywait -qq -t 5 -e modify,create "${DB_PATH}-wal" "$DB_PATH" 2>/dev/null
    done
