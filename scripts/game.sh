#!/bin/sh

## Send whatsApp message
wacli sync --follow --max-messages 250000 --max-db-size 2GB
# WACLI_READONLY=1

# select
OPTIONS="11.0.0"
VAR=$(printf "$OPTIONS" | fzf --prompt="Select android image: ")
IMG=""$HOME/Public/Journal/chat/private/templates/playbook/text_game.txt

# recent
sqlit query -c "GAME" -q \
"SELECT chat_jid, msg_id, datetime(ts, 'unixepoch') AS at, display_text
FROM messages
WHERE deleted_at IS NULL
ORDER BY ts DESC
LIMIT 20" --format json | fx

# fzf
(
    RELOAD='reload:rg --column --color=always --smart-case {q} || :'
    fzf --disabled --ansi \
        --bind "start:""$RELOAD" --bind "change:""$RELOAD" \
        --bind 'enter:become:vim {1} +{2}' \
        --delimiter : \
        --preview 'bat --style=full --color=always --highlight-line {2} {1}' \
        --preview-window '~4,+{2}+4/3,<80(up)' \
        --prompt "send a message : "
)
