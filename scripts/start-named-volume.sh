#!/bin/bash
set -euo pipefail
umask 077

fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

usage() {
    printf 'Usage: %s [SMB_MOUNT_PATH] [VOLUME_LABEL]\n' "${0##*/}"
    printf 'Omit either value to enter it interactively. Quote paths and labels with spaces.\n'
}

# Compare whole mount paths, including literal spaces, against macOS's mount table.
is_mount_point() {
    local path=$1
    shift
    /sbin/mount "$@" | PILOT_MOUNT_PATH="$path" /usr/bin/awk '
        {
            sub(/ \([^()]+\)$/, "")
            separator = index($0, " on ")
            if (separator && substr($0, separator + 4) == ENVIRON["PILOT_MOUNT_PATH"]) {
                found = 1
            }
        }
        END { exit !found }
    '
}

require_owned_directory() {
    [[ ! -L "$1" ]] || fail "The pilot folder is a symbolic link: $1"
    if [[ ! -e "$1" ]]; then
        /bin/mkdir "$1" || fail "Could not create the pilot folder: $1"
    fi
    [[ -d "$1" && -O "$1" && -w "$1" ]] || fail "You need an owned, writable folder at: $1"
}

if [[ "${1-}" == "--help" || "${1-}" == "-h" ]]; then
    usage
    exit 0
fi
if [[ $# -gt 2 ]]; then
    usage >&2
    exit 2
fi

source_input=${1-}
label=${2-}
if [[ -z "$source_input" ]]; then
    printf 'Path of the mounted SMB share (paste without quotes): '
    IFS= read -r source_input || fail "No SMB mount path was entered."
fi
if [[ -z "$label" ]]; then
    printf 'Volume label (for example, Recorder 1): '
    IFS= read -r label || fail "No volume label was entered."
fi

case "$source_input" in
    "~") source_input=$HOME ;;
    "~/"*) source_input="$HOME/${source_input:2}" ;;
esac
[[ -n "$source_input" ]] || fail "Enter the path of the mounted SMB share."
[[ "$source_input" != *[[:cntrl:]]* ]] || fail "The source path contains a control character."
[[ "$label" == *[![:space:]]* && "$label" != "." && "$label" != ".." ]] ||
    fail "Enter a volume label."
[[ "$label" != */* && "$label" != *:* && "$label" != *[[:cntrl:]]* ]] ||
    fail "Use a volume label without slashes, colons, or control characters."

source_mount=$(cd -P -- "$source_input" >/dev/null && pwd -P) ||
    fail "Could not open the source folder: $source_input"
is_mount_point "$source_mount" -t smbfs ||
    fail "The source must be the root of a mounted SMB share: $source_mount"

case "$(/usr/bin/uname -m)" in
    arm64) architecture=arm64 ;;
    x86_64) architecture=amd64 ;;
    *) fail "This pilot supports Apple silicon and Intel Macs." ;;
esac
script_dir=$(cd -P -- "$(/usr/bin/dirname "$0")" >/dev/null && pwd -P)
bundled_rclone="$script_dir/bin/rclone-darwin-$architecture"
if [[ -n "${RCLONE_BIN:-}" ]]; then
    rclone=$RCLONE_BIN
elif [[ -f "$bundled_rclone" && -x "$bundled_rclone" ]]; then
    rclone=$bundled_rclone
else
    rclone=$(type -P rclone) ||
        fail "Keep the bundled bin folder next to this launcher, add rclone to PATH, or set RCLONE_BIN."
    [[ "$rclone" == /* ]] || rclone="$PWD/$rclone"
fi
[[ "$rclone" == /* && -f "$rclone" && -x "$rclone" ]] ||
    fail "rclone must be an executable at an absolute path: $rclone"

home_dir=$(cd -P -- "$HOME" >/dev/null && pwd -P) || fail "Could not locate your home folder."
volumes_dir="$home_dir/Volumes"
pilot_root="$volumes_dir/ShareBeacon Sources"
target="$pilot_root/$label"
if [[ "$target/" == "$source_mount/"* || "$source_mount/" == "$target/"* ]]; then
    fail "The pilot mount and SMB source must be in separate folders."
fi
for directory in "$volumes_dir" "$pilot_root" "$target"; do
    if is_mount_point "$directory"; then
        printf 'A volume is already mounted at %s. If it is an earlier pilot, unmount it first:\n' "$directory" >&2
        printf '  /sbin/umount %q\n' "$directory" >&2
        exit 1
    fi
    require_owned_directory "$directory"
done
[[ "$(/usr/bin/find "$target" -prune -type d -empty -print)" == "$target" ]] ||
    fail "The pilot mount folder must be empty: $target"

printf '\nStarting the read-only volume %s at:\n  %s\n' "$label" "$target"
printf 'Leave this window open while using the volume.\n'
printf 'After any active copy finishes, run this in a second Terminal window:\n'
printf '  /sbin/umount %q\n' "$target"
printf 'If it reports that the volume is busy, close files using it and retry.\n'
printf 'Close this window only after the unmount succeeds.\n\n'

exec "$rclone" nfsmount "$source_mount" "$target" \
    --config /dev/null --addr 127.0.0.1:0 --read-only \
    --vfs-cache-mode off --dir-cache-time 5s \
    -o ro -o inet -o soft
