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

get_chat_name() {
    TARGET_JID="$1"
    FALLBACK=$(printf '%s' "$TARGET_JID" | sed 's/@.*//')

    if [ -f "$DB_PATH" ]; then
        ESCAPED_JID=$(printf '%s' "$TARGET_JID" | sed "s/'/''/g")
        DB_NAME=$(sqlite3 "file:${DB_PATH}?mode=ro" \
            "SELECT COALESCE(
                NULLIF(MAX(chat_name), ''),
                NULLIF(MAX(CASE WHEN from_me = 0 THEN sender_name END), '')
             )
             FROM messages
             WHERE chat_jid = '$ESCAPED_JID';" 2>/dev/null)

            if [ "$DB_NAME" != "" ]; then
                printf '%s' "$DB_NAME" | sed 's/@.*//'
                return
            fi
        fi

        printf '%s' "$FALLBACK"
    }

    get_chat_history() {
        TARGET_JID="$1"
        [ ! -f "$DB_PATH" ] && return

        ESCAPED_JID=$(printf '%s' "$TARGET_JID" | sed "s/'/''/g")

        # messages with HH:MM timestamps, quoted reply previews, and (edited) tags
        sqlite3 -separator '|' "file:${DB_PATH}?mode=ro" \
        "SELECT
            COALESCE(
                strftime('%H:%M', CASE WHEN m.ts > 9999999999 THEN m.ts / 1000 ELSE m.ts END, 'unixepoch', 'localtime'),
                '--:--'
            ),
            m.from_me,
            COALESCE(NULLIF(m.sender_name, ''), 'Them'),
            CASE WHEN m.edited = 1 THEN ' (edited)' ELSE '' END,
            COALESCE(
                REPLACE(REPLACE(SUBSTR(COALESCE(
                    NULLIF(q.display_text, ''),
                    NULLIF(q.text, ''),
                    NULLIF(q.media_caption, ''),
                    CASE WHEN q.media_type != '' THEN '[' || q.media_type || ']' ELSE '' END
                ), 1, 35), CHAR(13), ' '), CHAR(10), ' '),
                ''
            ),
            REPLACE(REPLACE(COALESCE(
                NULLIF(m.display_text, ''),
                NULLIF(m.text, ''),
                NULLIF(m.media_caption, ''),
                CASE WHEN m.media_type != '' THEN '[' || m.media_type || ']' ELSE '[Attachment]' END
            ), CHAR(13), ' '), CHAR(10), ' ')
         FROM (
            SELECT rowid, ts, from_me, sender_name, display_text, text, media_caption, media_type, quoted_msg_id, edited
            FROM messages
            WHERE chat_jid = '$ESCAPED_JID'
              AND deleted_at IS NULL
              AND revoked = 0
            ORDER BY ts DESC, rowid DESC
            LIMIT 6
         ) m
         LEFT JOIN messages q
           ON q.chat_jid = '$ESCAPED_JID'
          AND q.msg_id = m.quoted_msg_id
          AND m.quoted_msg_id IS NOT NULL
          AND m.quoted_msg_id != ''
         ORDER BY m.ts ASC, m.rowid ASC;" 2>/dev/null |
        while IFS='|' read -r MSG_TIME FROM_ME SENDER EDITED_TAG QUOTE_TEXT BODY; do
            if [ "$FROM_ME" = "1" ]; then
                PREFIX="You"
            else
                PREFIX="$SENDER"
            fi

            if [ "$QUOTE_TEXT" != "" ]; then
                printf "  [%s] %s%s ↪ \"%s\": %s\n" "$MSG_TIME" "$PREFIX" "$EDITED_TAG" "$QUOTE_TEXT" "$BODY"
            else
                printf "  [%s] %s%s: %s\n" "$MSG_TIME" "$PREFIX" "$EDITED_TAG" "$BODY"
            fi
        done
    }

    build_header() {
        TARGET_JID="$1"
        DISPLAY_NAME="$2"
        HIST=$(get_chat_history "$TARGET_JID")

        if [ "$HIST" != "" ]; then
            printf "── Chat: %s ──────────────────\n%s\n────────────────────────────────────" "$DISPLAY_NAME" "$HIST"
        else
            printf "── Chat: %s (No recent history) ──" "$DISPLAY_NAME"
        fi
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
            CHAT_TITLE=$(get_chat_name "$RECIPIENT")
        else
            SELECTION=$(wacli --json chats list --limit 6 |
                jq -r '(if type == "array" then . else (.chats // .data // .items // []) end)[] | "\(.name // .Name // .push_name // .PushName // "Unknown") | \(.jid // .JID // .chat_jid)"' |
            fzf --prompt="Select recipient /(Esc to close): ")

            # Esc/Ctrl+C
            [ "$SELECTION" = "" ] && exit 0

            RECIPIENT=$(printf '%s' "$SELECTION" | awk -F ' \\| ' '{print $2}')
            SELECTED_NAME=$(printf '%s' "$SELECTION" | awk -F ' \\| ' '{print $1}')

            if [ "$SELECTED_NAME" != "" ] && [ "$SELECTED_NAME" != "Unknown" ]; then
                CHAT_TITLE="$SELECTED_NAME"
            else
                CHAT_TITLE=$(get_chat_name "$RECIPIENT")
            fi
        fi

        HEADER=$(build_header "$RECIPIENT" "$CHAT_TITLE")
        FZF_SOCK="/tmp/wa-fzf-$$.sock"
        rm -f "$FZF_SOCK"

        # Background watcher: updates fzf header live whenever wacli.db changes
        (
            PREV_HEADER="$HEADER"
            while [ ! -S "$FZF_SOCK" ]; do
                sleep 0.1
            done

            while [ -S "$FZF_SOCK" ]; do
                inotifywait -qq -t 2 -e modify,create "${DB_PATH}-wal" "$DB_PATH" 2>/dev/null
                [ ! -S "$FZF_SOCK" ] && break

                NEW_HEADER=$(build_header "$RECIPIENT" "$CHAT_TITLE")
                if [ "$NEW_HEADER" != "$PREV_HEADER" ]; then
                    PREV_HEADER="$NEW_HEADER"
                    curl -s --unix-socket "$FZF_SOCK" \
                        --data-binary "change-header($NEW_HEADER)" \
                        "http://localhost/" >/dev/null 2>&1
                fi
            done
        ) >/dev/null 2>&1 &
        WATCHER_PID=$!

        # history + live fzf listener
        MSG=$(grep -v '^[[:space:]]*$' "$MSG_FILE" |
            fzf --listen="$FZF_SOCK" \
                --prompt="Reply (Esc to close): " \
                --header="$HEADER" \
                --header-first \
            --layout=default)

        kill "$WATCHER_PID" 2>/dev/null
        rm -f "$FZF_SOCK"

        # Esc/Ctrl+C
        [ "$MSG" = "" ] && exit 0

        # popup
        if [ "$POPUP_MODE" = "1" ]; then
            send_message "$RECIPIENT" "$CHAT_TITLE" "$MSG"
            echo "✓✓ Sent. Refreshing..."
            sleep 0.5
        else
            printf "Sending to %s:\n> %s\nProceed? [Y/n]: " "$CHAT_TITLE" "$MSG"
            read -r CONFIRM

            case "$CONFIRM" in
                "" | [yY] | [yY][eE][sS])
                    send_message "$RECIPIENT" "$CHAT_TITLE" "$MSG"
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
