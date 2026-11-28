#!/bin/sh

DB_PATH="$HOME/.local/state/wacli/accounts/GAME/wacli.db"
MSG_FILE="$HOME/Public/Journal/chat/private/templates/playbook/text_game.txt"
POPUP_MODE=0
LOCKED_RECIPIENT=""

# parse
while [ "$#" -gt 0 ]; do
    case "$1" in
        --popup)
            POPUP_MODE=1
            shift
            ;;
        *)
            LOCKED_RECIPIENT="$1"
            shift
            ;;
    esac
done

get_chat_history() {
    TARGET_JID="$1"
    [ ! -f "$DB_PATH" ] && return

    # messages
    sqlite3 -separator '|' "file:${DB_PATH}?mode=ro" \
    "SELECT
            from_me,
            COALESCE(NULLIF(sender_name, ''), 'Them'),
            REPLACE(REPLACE(COALESCE(
                NULLIF(display_text, ''),
                NULLIF(text, ''),
                NULLIF(media_caption, ''),
                CASE WHEN media_type != '' THEN '[' || media_type || ']' ELSE '[Attachment]' END
            ), CHAR(13), ' '), CHAR(10), ' ')
         FROM (
            SELECT rowid, from_me, sender_name, display_text, text, media_caption, media_type
            FROM messages
            WHERE chat_jid = '$(printf '%s' "$TARGET_JID" | sed "s/'/''/g")'
              AND deleted_at IS NULL
              AND revoked = 0
            ORDER BY rowid DESC
            LIMIT 6
         )
         ORDER BY rowid ASC;" 2>/dev/null |
    while IFS='|' read -r FROM_ME SENDER BODY; do
        if [ "$FROM_ME" = "1" ]; then
            printf "  You: %s\n" "$BODY"
        else
            printf "  %s: %s\n" "$SENDER" "$BODY"
        fi
    done
}

send_message() {
    TARGET_JID="$1"
    TARGET_NAME="$2"
    MESSAGE_TEXT="$3"

    (
        if [ "${WA_MARK_READ:-1}" = "1" ]; then
            wacli chats mark-read --chat "$TARGET_JID" --receipts >/dev/null 2>&1
        fi

        if wacli send text --to "$TARGET_JID" --message "$MESSAGE_TEXT" >/dev/null 2>&1; then
            notify-send -a "WhatsApp" -t 2000 "WhatsApp" "Sent ✓✓ to $TARGET_NAME"
        else
            notify-send -a "WhatsApp" -u critical "WhatsApp" "Failed to send to $TARGET_NAME"
        fi
    ) >/dev/null 2>&1 &
}

while true; do
    clear

    # recipient
    if [ "$LOCKED_RECIPIENT" != "" ]; then
        RECIPIENT="$LOCKED_RECIPIENT"
    else
        RECIPIENT=$(wacli --json chats list --limit 6 |
            jq -r '(if type == "array" then . else (.chats // .data // .items // []) end)[] | "\(.name // .Name // .push_name // .PushName // "Unknown") | \(.jid // .JID // .chat_jid)"' |
            fzf --prompt="Select recipient (Esc to close): " |
        awk -F ' \\| ' '{print $2}')

        # Esc/Ctrl+C
        [ "$RECIPIENT" = "" ] && exit 0
    fi

    # recent
    HISTORY=$(get_chat_history "$RECIPIENT")
    CLEAN_JID=$(printf '%s' "$RECIPIENT" | sed 's/@.*//')

    if [ "$HISTORY" != "" ]; then
        HEADER=$(printf "── Chat: %s ──────────────────\n%s\n────────────────────────────────────" "$CLEAN_JID" "$HISTORY")
    else
        HEADER=$(printf "── Chat: %s (No recent history) ──" "$CLEAN_JID")
    fi

    # history
    MSG=$(grep -v '^[[:space:]]*$' "$MSG_FILE" |
        fzf --prompt="Reply (Esc to close): " \
            --header="$HEADER" \
            --header-first \
        --layout=reverse)

    # Esc/Ctrl+C
    [ "$MSG" = "" ] && exit 0

    # popup
    if [ "$POPUP_MODE" = "1" ]; then
        send_message "$RECIPIENT" "$CLEAN_JID" "$MSG"
        echo "✓✓ Sent. Refreshing..."
        sleep 0.5
    else
        printf "Sending to %s:\n> %s\nProceed? [Y/n]: " "$CLEAN_JID" "$MSG"
        read -r CONFIRM

        case "$CONFIRM" in
            "" | [yY] | [yY][eE][sS])
                send_message "$RECIPIENT" "$CLEAN_JID" "$MSG"
                echo "✓✓ Sent. "
                sleep 0.5
                ;;
            *)
                echo "Chat..."
                sleep 0.3
                ;;
        esac
    fi
done
