#!/bin/bash
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")"

label=com.abpai.KeepingYouAwake.lid
helper=/Library/PrivilegedHelperTools/$label
plist=/Library/LaunchDaemons/$label.plist
app="KeepingYouAwake Lid.app"

fail() { echo "$*" >&2; exit 1; }
[[ $EUID != 0 ]] || fail "Run as your normal user. The installer will ask for administrator access."
[[ $# == 0 || ( $# == 1 && $1 == --uninstall ) ]] || fail "Usage: Install.command [--uninstall]"

if [[ $# == 0 ]]; then
    # Bind XPC access to this architecture's signed app and the installing user.
    codesign --verify --strict --deep -R='identifier "com.abpai.KeepingYouAwake"' "$app"
    codesign --verify --strict -R="identifier \"$label\"" LidHelper
    hash=$(codesign -dvvv --architecture "$(uname -m)" "$app" 2>&1 | awk -F= '$1 == "CDHash" {print $2}')
    [[ $hash =~ ^[a-f0-9]{40}$ ]] || fail "Could not identify the app build."
    config=$(mktemp)
    trap 'rm -f "$config"' EXIT
    cat > "$config" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
    <key>Label</key><string>$label</string>
    <key>ProgramArguments</key>
    <array><string>$helper</string><string>$hash</string><string>$EUID</string></array>
    <key>MachServices</key><dict><key>$label</key><true/></dict>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
</dict></plist>
PLIST
    plutil -lint "$config"
fi

sudo -v
[[ ! -e /var/db/$label.active ]] || fail "End the closed-lid session and wait for sleep to be restored before trying again."
if sudo launchctl print "system/$label" >/dev/null 2>&1; then
    sudo launchctl bootout "system/$label"
fi
if [[ $# == 1 ]]; then
    sudo rm -f "$plist" "$helper"
    echo "Removed the closed-lid helper."
    exit
fi

[[ -d /Library/PrivilegedHelperTools ]] || sudo install -d -o root -g wheel -m 755 /Library/PrivilegedHelperTools
sudo install -o root -g wheel -m 755 LidHelper "$helper"
sudo install -o root -g wheel -m 644 "$config" "$plist"
sudo launchctl bootstrap system "$plist"
echo "Open $app and enable Keep Awake With Lid Closed in Advanced settings."
