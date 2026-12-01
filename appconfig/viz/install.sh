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
        [[ -t 0 ]] && { read -t 5 -n 2 -p $'\e[1;32mInstall visidata, gridcraft, mail ? [y/n] (default: '"$default"$')\e[0m\n' resp || resp=$default; }
    fi
    response=$(echo "$resp" | sed -r 's/(.*)$/\1=/')

    if [[ $response =~ ^(y|Y)=$ ]]; then

        toilet Installing visidata -t --filter metal -f smmono12

        sudo apt install -y python3-lxml python3-pandas python3-h5py python3-yaml python3-requests python3-tz python3-virtualenv python3-genshi python-lxml-doc img2pdf datamash pdftk

        # pipx
        /home/linuxbrew/.linuxbrew/bin/pipx install visidata posting sqlit-tui
        sudo ln -sf ~/.local/share/pipx/venvs/visidata/bin/vd /usr/bin/vd

        # packages
        /home/linuxbrew/.linuxbrew/bin/pipx inject visidata dependency anthropic \
            datapackage pypng pdfminer.six ptpython pytz PyYAML lxml \
            xlrd openpyxl pyxlsb h5py pyreadstat requests IPython \
            virtualenv tomli tabulate odfpy

        mkdir -p ~/.config/{visidata,zathura}
        # cp -f "$APP_PATH"/visidata/* ~/.config/visidata
        pv "$APP_PATH"/visidatarc >~/.visidatarc

        # grid
        sudo apt remove --purge libreoffice* -qy ||
        sudo apt install -y zathura mupdf mupdf-tools faketime xsltproc htmldoc pandoc pdf-presenter-console

        toilet Installing jq -t --filter metal -f smmono12

        # jq
        cd /tmp
        [ -e jq ] && rm -rf jq
        git clone https://github.com/jqlang/jq
        cd jq
        git submodule update --init # if building from git to get oniguruma
        autoreconf -i               # if building from git
        ./configure --with-oniguruma=builtin
        make clean # if upgrading from a version previously built from source
        make -j"$(nproc)"
        make check
        sudo make install

        # craft
        toilet Installing gridcraft -t --filter metal -f smmono12

        cd /tmp
        curl -s https://api.github.com/repos/storytold/gridcraft/releases/latest |
        jq -r '.assets[] | select(.name | contains ("_64.deb")) | .browser_download_url' | head -n 1 |
        xargs -I {} wget {}

        # mail
        curl -s https://api.github.com/repos/UCSLabs/mailcraft/releases/latest |
        jq -r '.assets[] | select(.name | contains ("_64.deb")) | .browser_download_url' | head -n 1 |
        xargs -I {} wget {}
        sudo dpkg -i ./*.deb

        break
    elif [[ $response =~ ^(n|N)=$ ]]; then
        break
    else
        echo " What? \"""$resp\" is not a correct answer. Try y+Enter."
    fi
done
