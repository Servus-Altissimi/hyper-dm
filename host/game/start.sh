#!/bin/bash
# Updates the game, puts the mod in and starts it. It ends when Steam says there is a new version, and Docker starts it again.
~/steamcmd/steamcmd.sh +force_install_dir /game +login anonymous +app_update 232370 +quit
ln -sfn ~/steamcmd/linux64 ~/.steam/sdk64
cp -r /mod/. /game/hl2mp/custom/
cd /game || exit 1
export LD_LIBRARY_PATH=/game/bin/linux64:/game
stdbuf -oL ./srcds_linux64 -game hl2mp -console -norestart $EXTRA +ip 0.0.0.0 -port 27015 +maxplayers 25 +exec hyperdm_server \
    +servercfgfile hyperdm_match.cfg +rcon_password "$RCON_PASSWORD" +map "$(head -n 1 hl2mp/custom/hyperdm/cfg/hyperdm_mapcycle.txt)" 2>&1 < /dev/null |
    while IFS= read -r line; do
        echo "$line"
        [[ $line == *MasterRequestRestart* ]] && pkill srcds_linux64
    done
