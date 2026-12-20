
# started from the RetroPie desktop launcher (see /usr/local/bin/retropie-switch)
if [ "$(tty)" = /dev/tty1 ] && [ -e /run/retropie-requested ]; then
    sudo rm -f /run/retropie-requested
    emulationstation
    sudo systemctl start lightdm
fi
