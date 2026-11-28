#!/bin/bash
set -euo pipefail
host=${SSH_HOST:-127.0.0.1}
user=${SSH_USER:-root}
port=${SSH_PORT:-2222}
[[ $host =~ ^[a-zA-Z0-9._-]+$ && $user =~ ^[a-zA-Z0-9._-]+$ && $port =~ ^[0-9]+$ ]] || { echo 'Invalid SSH_HOST, SSH_USER or SSH_PORT' >&2; exit 2; }
ssh -p "$port" "$user@$host" 'dpkg -r com.yyyywaiwai.airquick dev.airquick && rm -f /var/jb/Library/MobileSubstrate/DynamicLibraries/AirQuick.plist.disabled'
