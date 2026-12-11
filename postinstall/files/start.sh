#!/bin/bash
# Front-panel LCD, buttons and HDD LED for the ASUSTOR AS7004T (openlcmd).
# Copied to RAM and started from the go file at every boot.
pkill -x openlcmd 2>/dev/null
cp /boot/config/plugins/openlcmd/openlcmd /usr/local/sbin/openlcmd
chmod +x /usr/local/sbin/openlcmd
nohup /usr/local/sbin/openlcmd > /var/log/openlcmd.log 2>&1 &
