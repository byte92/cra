#!/bin/bash
# Run as the signed-in Mac mini owner from a trusted Max checkout.
set -euo pipefail
umask 077
label=com.byte92.cra.max-engine
domain="gui/$(id -u)"
dir="$HOME/Library/Application Support/OruEngineWatch"
plist="$HOME/Library/LaunchAgents/$label.plist"
source_dir="$(cd "$(dirname "$0")" && pwd)"
export PATH=/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin
export GH_PROMPT_DISABLED=1 GH_NO_UPDATE_NOTIFIER=1 GIT_TERMINAL_PROMPT=0

# Leave the running job and its persistent state untouched on a failed preflight.
test "$(/opt/homebrew/bin/gh api user --jq .login)" = byte92
/bin/launchctl print "$domain" >/dev/null
/usr/bin/python3 -I "$source_dir/engine_watch.py" --check-only
mkdir -p "$dir" "$(dirname "$plist")"
stage="$(mktemp -d "$dir/.install.XXXXXX")"
loaded=0
changing=0
targets=("$dir/engine_watch.py" "$dir/engine_check.py" "$dir/engine_policy.py" "$dir/engine-security.py" "$plist")

finish() {
    local rc=$? target old
    trap - EXIT
    if [ "$changing" = 1 ]; then
        echo "Restoring the previous agent from $stage/old" >&2
        if /bin/launchctl print "$domain/$label" >/dev/null 2>&1; then
            /bin/launchctl bootout "$domain/$label"
        fi
        for target in "${targets[@]}"; do
            old="$stage/old/${target##*/}"
            if [ -f "$old" ]; then cp -p "$old" "$target"; else rm -f "$target"; fi
        done
        if [ "$loaded" = 1 ]; then /bin/launchctl bootstrap "$domain" "$plist"; fi
    fi
    rm -rf "$stage"
    exit "$rc"
}
trap finish EXIT
mkdir "$stage/old"
for name in engine_watch.py engine_check.py engine_policy.py ../engine-security.py; do
    install -m 600 "$source_dir/$name" "$stage/${name##*/}"
done
/usr/bin/python3 -I - "$label" "$dir" "$stage/$label.plist" <<'PY'
import os, plistlib, sys
label, directory, path = sys.argv[1:]
with open(path, "wb") as file:
    plistlib.dump({
        "Label": label,
        "ProgramArguments": ["/usr/bin/python3", "-I", directory + "/engine_watch.py", "--notify"],
        "WorkingDirectory": directory,
        "EnvironmentVariables": {k: os.environ[k] for k in
                                 ("PATH", "GH_PROMPT_DISABLED", "GH_NO_UPDATE_NOTIFIER", "GIT_TERMINAL_PROMPT")},
        "RunAtLoad": True, "StartInterval": 3600, "Umask": 0o077,
    }, file)
PY
/usr/bin/plutil -lint "$stage/$label.plist"
for target in "${targets[@]}"; do
    test ! -L "$target"
    if [ -e "$target" ]; then cp -p "$target" "$stage/old/"; fi
done
if /bin/launchctl print "$domain/$label" >/dev/null 2>&1; then
    test -f "$plist"
    loaded=1
    /bin/launchctl bootout "$domain/$label"
fi
changing=1
for target in "${targets[@]}"; do mv "$stage/${target##*/}" "$target"; done
/bin/launchctl bootstrap "$domain" "$plist"
changing=0
