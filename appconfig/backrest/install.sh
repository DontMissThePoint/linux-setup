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
        [[ -t 0 ]] && { read -t 10 -n 2 -p $'\e[1;32mSet up zerobyte? (Encrypted backups, syncthing) [y/n] (default: '"$default"$')\e[0m\n' resp || resp=$default; }
    fi
    response=$(echo "$resp" | sed -r 's/(.*)$/\1=/')

    if [[ $response =~ ^(y|Y)=$ ]]; then

        toilet Installing backrest -t --filter metal -f smmono12

        # 127.0.0.1:9898
        curl -fsSL https://raw.githubusercontent.com/garethgeorge/backrest/main/install.sh | bash -s -- --allow-remote-access

        # uninstall
        # curl -fsSL https://raw.githubusercontent.com/garethgeorge/backrest/main/install.sh | bash -s -- --uninstall

        sudo apt install -y gnupg2 curl apt-transport-https

        toilet Settingup syncthing -t -f future

        # syncthing
        if [ ! -e /etc/apt/sources.list.d/syncthing.list ]; then

            curl -fsSL https://syncthing.net/release-key.txt | sudo gpg --dearmor -o /etc/apt/trusted.gpg.d/syncthing.gpg
            echo "deb https://apt.syncthing.net/ syncthing stable" | sudo tee /etc/apt/sources.list.d/syncthing.list
            sudo apt update

        fi
        sudo apt install -y syncthing
        sudo systemctl enable syncthing@"$USER".service
        sudo systemctl start syncthing@"$USER".service
        # sudo systemctl status syncthing@$USER.service

        # open port 22000 firewall
        sudo ufw allow 22000/tcp

        #access the web UI
        # localhost:8384/
        mkdir -p ~/Public/{Journal,Notes} ~/Documents/Scorecard ~/Pictures/Android\ Camera

        # nextcloud
        toilet Settingup nextcloud -t -f future

        the_ppa=xtradeb/apps
        if ! grep -q "^deb .*$the_ppa" /etc/apt/sources.list /etc/apt/sources.list.d/*; then
            sudo add-apt-repository -y ppa:xtradeb/apps
            sudo apt update
            sudo apt install -y shutter nextcloud-desktop
        fi

        # sysd-manager
        sudo /home/linuxbrew/.linuxbrew/bin/dra \
            download --select '*_amd64.deb' -i plrigaux/sysd-manager

        # Rclone
        /home/linuxbrew/.linuxbrew/bin/rclone config
        # rclone rcd --rc-web-gui

        # Gdrive
        /home/linuxbrew/.linuxbrew/bin/pipx install gdown
        echo "Done."

        break
    elif [[ $response =~ ^(n|N)=$ ]]; then
        break
    else
        echo " What? \"$resp\" is not a correct answer. Try y+Enter."
    fi
done
