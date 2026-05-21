#!/bin/sh

set -eu

SCRIPT_NAME="kzones"
MODE="normal"

usage() {
    cat <<EOF
Usage: $(basename "$0") [--normal|--restart]

Clean-reload KZones in a KDE Wayland session. Unloads the running script,
wipes cached files, cleans stale shortcuts, rebuilds, reinstalls, and reloads.

Options:
  --normal    Reconfigure KWin and (re)start scripting. Default.
  --restart   Replace KWin entirely. Use after changing shortcut declarations,
              signal handlers, or metadata.json.
  -h, --help  Show this help.
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --normal)
            MODE="normal"
            ;;
        --restart|--full|--kwin-restart)
            MODE="restart"
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "$(basename "$0"): Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
    shift
done

if [ "${XDG_SESSION_TYPE:-}" != "wayland" ]; then
    echo "$(basename "$0"): KZones reload supports Wayland sessions only." >&2
    exit 1
fi

for command in make kwriteconfig6 qdbus6 kpackagetool6; do
    if ! command -v "${command}" >/dev/null 2>&1; then
        echo "$(basename "$0"): Missing required command: ${command}" >&2
        exit 1
    fi
done

REPO_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "${REPO_DIR}"

echo "KZones clean reload (${MODE})"
echo "Repository: ${REPO_DIR}"

echo
echo "1. Unloading running script (if loaded)..."
qdbus6 org.kde.KWin /Scripting unloadScript "${SCRIPT_NAME}" >/dev/null 2>&1 || true

echo "2. Removing installed package and cached files..."
kpackagetool6 --type=KWin/Script -r "${SCRIPT_NAME}" >/dev/null 2>&1 || true
rm -rf "${HOME}/.local/share/kwin/scripts/${SCRIPT_NAME}"

echo "3. Cleaning stale global shortcuts..."
qdbus6 org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component.cleanUp >/dev/null 2>&1 || true

echo "4. Packaging and installing fresh build..."
make install

echo "5. Enabling ${SCRIPT_NAME} in kwinrc..."
kwriteconfig6 --file kwinrc --group Plugins --key "${SCRIPT_NAME}Enabled" true

if [ "${MODE}" = "restart" ]; then
    echo
    echo "6. Restarting KWin (full replace)..."
    qdbus6 org.kde.KWin /KWin org.kde.KWin.replace
    echo
    echo "KWin restart requested."
else
    echo
    echo "6. Reconfiguring KWin and starting scripting..."
    qdbus6 org.kde.KWin /KWin reconfigure
    qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.start
    echo
    echo "Normal reload requested."
fi

echo
echo "Next steps:"
echo "  - Watch recent logs:"
echo "      journalctl --user -u plasma-kwin_wayland --since \"1 minute ago\" | grep -i ${SCRIPT_NAME}"
echo "  - Confirm shortcut actions registered:"
echo "      qdbus6 org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component.shortcutNames | grep -i ${SCRIPT_NAME}"
echo "  - If shortcuts or signal callbacks still look stale, rerun:"
echo "      bin/reload-clean.sh --restart"
