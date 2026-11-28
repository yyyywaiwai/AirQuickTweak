#!/bin/bash
set -euo pipefail
check_package=(./scripts/check-package.sh)
if [[ ${1:-} == --legacy ]]; then check_package+=(--legacy); shift; fi
[[ $# == 1 && -f $1 ]] || { echo "Usage: $0 [--legacy] package.deb" >&2; exit 2; }
package="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
cd "$(dirname "$0")/.."
"${check_package[@]}" "$package"
host=${SSH_HOST:-127.0.0.1}
user=${SSH_USER:-root}
port=${SSH_PORT:-2222}
[[ $host =~ ^[a-zA-Z0-9._-]+$ && $user =~ ^[a-zA-Z0-9._-]+$ && $port =~ ^[0-9]+$ ]] || { echo 'Invalid SSH_HOST, SSH_USER or SSH_PORT' >&2; exit 2; }
remote="/tmp/airquick-$$.deb"
scp -P "$port" "$package" "$user@$host:$remote"
ssh -p "$port" "$user@$host" "dpkg -i '$remote'; result=\$?; rm -f '$remote'; exit \$result"
