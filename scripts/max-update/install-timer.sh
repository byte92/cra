#!/bin/bash
# Run on the Mac mini as the logged-in runner owner, outside the Actions workspace.
set -euo pipefail
umask 077
label=com.byte92.cra.max-sync
domain="gui/$(id -u)"
dir="$HOME/Library/Application Support/CraMaxSync"
plist="$HOME/Library/LaunchAgents/$label.plist"
source_dir="$(cd "$(dirname "$0")" && pwd)"
test "$(/opt/homebrew/bin/gh api user --jq .login)" = byte92
/bin/launchctl print "$domain" >/dev/null
/usr/bin/python3 -I "$source_dir/poll.py"
mkdir -p "$dir" "$HOME/Library/LaunchAgents"
install -m 600 "$source_dir/poll.py" "$dir/poll.py.new"
/usr/bin/python3 -I - "$label" "$dir" "$plist.new" <<'PY'
import plistlib, sys
label, directory, path = sys.argv[1:]
with open(path, "wb") as file:
    plistlib.dump({
        "Label": label,
        "ProgramArguments": ["/usr/bin/python3", "-I", directory + "/poll.py", "--dispatch"],
        "WorkingDirectory": directory,
        "EnvironmentVariables": {"PATH": "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin",
                                 "GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1"},
        "RunAtLoad": True, "StartInterval": 300, "Umask": 0o077,
    }, file)
PY
/usr/bin/plutil -lint "$plist.new"
if /bin/launchctl print "$domain/$label" >/dev/null 2>&1; then
    /bin/launchctl bootout "$domain/$label"
fi
mv "$dir/poll.py.new" "$dir/poll.py"
mv "$plist.new" "$plist"
/bin/launchctl bootstrap "$domain" "$plist"
