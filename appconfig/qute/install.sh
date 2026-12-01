#!/bin/bash

set -e

trap 'last_command=$current_command; current_command=$BASH_COMMAND' DEBUG
trap 'echo "$0: \"${last_command}\" command failed with exit code $?"' ERR

# get the path to this script
APP_PATH=$(dirname "$0")
APP_PATH=$( (cd "$APP_PATH" && pwd) )

unattended=0
subinstall_params=""
for param in "$@"; do
    echo "$param"
    if [ "$param=--unattended" ]; then
        echo "installing in unattended mode"
        unattended=1
        subinstall_params="--unattended"
    fi
done

default=y
while true; do
    if [[ "$unattended" == "1" ]]; then
        resp=$default
    else
        [[ -t 0 ]] && { read -t 10 -n 2 -p $'\e[1;32mInstall qutebrowser? [y/n] (default: '"$default"$')\e[0m\n' resp || resp=$default; }
    fi
    response=$(echo "$resp" | sed -r 's/(.*)$/\1=/')

    if [[ $response =~ ^(y|Y)=$ ]]; then

        toilet Installing qutebrowser -t --filter metal -f smmono12
        cd "$APP_PATH"/../../submodules/qutebrowser
        sudo apt-get -y install --no-install-recommends libsm6 libxext6 ffmpeg ca-certificates python3 python3-venv libgl1 libxkbcommon-x11-0 libfontconfig1 libglib2.0-0 libdbus-1-3 libxcb-cursor0 libxcb-icccm4 libxcb-keysyms1 libxcb-shape0 libnss3 libxcomposite1 libxdamage1 libxrender1 libxrandr2 libxtst6 libxi6 gstreamer1.0-plugins-{bad,base,good,ugly} python3-pyqt5.qtquick python3-pyqt5.qtsql python3-pyqt5.qtopengl asciidoc python3-pyqt6 PyQt6.QtWebEngine qt5ct qt6ct libsecret-tools

        # display
        # plugins: vkkhrdisplay, minimal, eglfs, vnc, offscreen, linuxfb, minimalegl, xcb
        export QT_QPA_PLATFORM=xcb

        # env
        /usr/bin/python3 ./scripts/mkvenv.py --pyqt-type link

        #.venv/bin/$HOMEBREW_PREFIX/bin/python3 -m qutebrowser
        mkdir -p ~/.qutebrowser
        rm -fr ~/.qutebrowser/.venv && mv ./.venv ~/.qutebrowser/

        # wrapper script
        printf '#!/bin/bash\n' >"$APP_PATH"/qutebrowser_env

        echo -e '~/.qutebrowser/.venv/bin/python3 -m qutebrowser "$@"' >>"$APP_PATH"/qutebrowser_env

        chmod +x "$APP_PATH"/qutebrowser_env
        sudo mv -f "$APP_PATH"/qutebrowser_env /bin/qutebrowser
        sudo ln -sf /bin/qutebrowser /usr/local/bin/qutebrowser
        sudo cp "$APP_PATH"/../../submodules/qutebrowser/misc/org.qutebrowser.qutebrowser.desktop /usr/share/applications/org.qutebrowser.qutebrowser.desktop

        # default
        sudo update-alternatives --install /usr/bin/x-www-browser x-www-browser /usr/local/bin/qutebrowser 210
        sudo apt remove --purge -y firefox

        # flavor
        mkdir -p ~/.config/qutebrowser ~/.local/share/qutebrowser/{greasemonkey,sessions}
        cp -fr "$APP_PATH"/catppuccin ~/.config/qutebrowser/
        ln -sf "$APP_PATH"/config_template.py ~/.config/qutebrowser/config.py
        ln -sf "$APP_PATH"/js.sites ~/.config/qutebrowser/js.sites
        rm -fr "$APP_PATH"/sessions/before* ~/.local/share/qutebrowser/sessions
        ln -sf "$APP_PATH"/sessions ~/.local/share/qutebrowser/sessions

        # userscripts
        cd scripts
        /usr/bin/python3 -m dictcli install "en-US"
        sudo apt install -y libxml2-dev libxslt-dev libjs-pdf qrencode

        cd ~/.config/qutebrowser
        ln -sf "$APP_PATH"/../../submodules/qutebrowser/misc/userscripts ./userscripts

        rm -fr "$GIT_PATH"/linux-setup/submodules/qutebrowser/misc/userscripts/userscripts

        # greasmonkey
        echo "Loading ..."
        cd ~/.local/share/qutebrowser/greasemonkey
        xargs -n1 curl -LO <"$APP_PATH"/js.greasyforks
        pv "$APP_PATH/tosorted-polyfill.user.js" >~/.local/share/qutebrowser/greasemonkey/tosorted-polyfill.user.js

        # QT
        num=$(grep -ow "QT_QPA_PLATFORMTHEME=qt5ct" /etc/environment | wc -l)
        if [ "$num" -lt "1" ]; then

            echo "Override QT themes..."
            echo 'QT_QPA_PLATFORMTHEME=qt5ct' |
            sudo tee -a /etc/environment >/dev/null

        fi

        # screenshots <space>dp
        mkdir -p ~/Pictures/Screenshots

        # modules
        npm config set strict-ssl=false

        toilet Installing opencode -t --filter metal -f smmono12
        npm config set prefix ~/.local
        # npm config delete prefix

        npm install --loglevel=error -g @openai/codex @opencode/cli@latest @google/gemini-cli@latest \
            @mozilla/readability terminal-image-cli qutejs libgen-downloader

        # pip install --break-system-packages -U llama-cloud-services dotenv halo forx

        # skill
        codex plugin marketplace add fcakyon/claude-codex-settings
        codex plugin marketplace add adelaidasofia/parse-mcp

        # advisor
        codex plugin add humanize@claude-settings
        codex plugin add codex-advisor@claude-settings

        # parsers
        # markitdown (free, fast, MIT).
        # Docling (table-heavy, scanned PDFs)
        # LlamaParse (cloud, BYOK)
        codex plugin add parse-mcp@parse-mcp

        # mcp
        codex mcp add gridcraft gridcraft-cli mcp
        codex mcp add mailcraft mailcraft-cli mcp
        # codex mcp add whatsapp whatsmeow-mcp

        # ai
        cd ~/VirtualMachines
        if [ ! -e "$HOME"/VirtualMachines/Libre-Chat ]; then

            git clone https://github.com/LibreChat-AI/LibreChat &&
            mv ~/VirtualMachines/LibreChat ~/VirtualMachines/Libre-Chat
        fi
        # http://localhost:3080
        cd Libre-Chat

        echo -e "Adding API keys.."

        # env
        cp .env.example .env
        pv "$APP_PATH/librechat.yaml" >librechat.yaml
        pv "$APP_PATH/docker-compose.override.yml" >docker-compose.override.yml

        # api
        sed -i -e 's/^#*\s*\(OPENROUTER_KEY\).*/\1=user_provided/g' .env
        sed -i -e 's/^#*\s*\(GEMINI_API_KEY\).*/\1=user_provided/g' .env

        # session
        sed -i "s/^\(ADMIN_PANEL_SESSION_SECRET=\).*/\1$(openssl rand -hex 32)/" .env
        sed -i "s/^\(CREDS_KEY=\).*/\1$(openssl rand -hex 32)/" .env
        sed -i "s/^\(CREDS_IV=\).*/\1$(openssl rand -hex 16)/" .env
        sed -i "s/^\(JWT_SECRET=\).*/\1$(openssl rand -hex 32)/" .env
        sed -i "s/^\(JWT_REFRESH_SECRET=\).*/\1$(openssl rand -hex 32)/" .env

        # upgrade
        # docker images -a | grep "librechat" | awk '{print $3}' | xargs docker rmi
        # git pull
        # docker compose pull
        # docker compose up -d --remove-orphans

        break
    elif [[ $response =~ ^(n|N)=$ ]]; then
        break
    else
        echo " What? \"$resp\" is not a correct answer. Try y+Enter."
    fi
done
