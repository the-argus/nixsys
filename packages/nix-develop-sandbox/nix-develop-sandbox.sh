#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: nix-develop-sandbox <project-dir[#target]> [nix develop args...]

  <project-dir[#target]>   Path to the project root, optionally followed by a flake
                           output attribute in the same form as 'nix develop'
                           (e.g. /path/to/project or /path/to/project#gcc14).
                           The project root is mounted read-write in the sandbox.
  [nix develop args]       Any additional flags accepted by 'nix develop' (--profile,
                           --command, etc.).

Environment:
  NIX_DEVELOP_SANDBOX_ENV_DIR   Directory containing flake.nix, flake.sandbox and
                                _sandbox_home.
                                Can either be an absolute path or a path relative
                                to the project root.
                                Default: ..

Examples:
  # Open an interactive shell in the default dev shell:
  nix-develop-sandbox /path/to/project

  # Open an interactive shell in a specific dev shell:
  nix-develop-sandbox /path/to/project#gcc14

  # Pass extra nix develop flags:
  nix-develop-sandbox /path/to/project#gcc14 --profile /path/gc_root --command zsh

  # Run tests non-interactively:
  nix-develop-sandbox /path/to/project#gcc14 --command bash -c 'ctest --test-dir build -j6'
EOF
    exit 1
}

[ $# -eq 0 ] && usage

RAW_PROJECT_DIR="${1%%#*}" # sh parameter expansion, match the longest pattern succeeded by #... (extract path/to/project from path/to/project#devShellName)
PROJECT_DIR="$(cd "$RAW_PROJECT_DIR" && pwd)"
FLAKE_OUTPUT_ATTRIBUTE="${1#"$RAW_PROJECT_DIR"}"
shift # remove the flake arg so the args list is just the remaining ones which will be passed to nix
ENV_DIR="$(cd "$PROJECT_DIR" && cd "${NIX_DEVELOP_SANDBOX_ENV_DIR:-..}" && pwd)"
SANDBOX_HOME_DIR="$ENV_DIR/_sandbox_home"

command -v bwrap >/dev/null 2>&1 || { echo "bwrap not found"; exit 1; }
NIX_BIN_REAL=$(readlink -f "$(command -v nix)") || { echo "nix not found"; exit 1; }
NIX_EXTRA_FLAGS=(--extra-experimental-features "nix-command flakes")
HOST_SHELL_PROGRAM_NAME="${SHELL##*/}"

build_flake_nixpackage() {
    "$NIX_BIN_REAL" "${NIX_EXTRA_FLAGS[@]}" build --no-link --print-out-paths --inputs-from "$ENV_DIR" "nixpkgs#$1^${2:-out}"
}

has_command_argument() {
    local argument
    for argument in "$@"; do
        [[ "$argument" == -c || "$argument" == --command ]] && return 0
    done
    return 1
}

warn_if_env_dir_is_writable_in_sandbox() {
    local index writable_source
    for index in "${!bwrap_arguments[@]}"; do
        [ "${bwrap_arguments[index]}" = --bind ] || continue
        writable_source=$(readlink -f "${bwrap_arguments[index + 1]}")
        if [[ "$ENV_DIR/" == "$writable_source/"* ]]; then
            echo "nix-develop-sandbox: warning: $ENV_DIR is inside $writable_source, which is mounted read-write in the sandbox." \
                 "Processes in the sandbox could potentially edit flake.nix and flake.sandbox config files." >&2
        fi
    done
}

mkdir -p "$SANDBOX_HOME_DIR"

"$NIX_BIN_REAL" "${NIX_EXTRA_FLAGS[@]}" flake lock "$ENV_DIR"

bash_package=$(build_flake_nixpackage bash)
coreutils_package=$(build_flake_nixpackage coreutils)
zsh_package=$(build_flake_nixpackage zsh)
keyutils_package=$(build_flake_nixpackage keyutils)
jq_package=$(build_flake_nixpackage jq bin)

# flake.nix will be inside of a git repo so copy that repo into the store and only mount that. ideally nobody is commit secrets or anything to this env repo
archived_env_flake_path=$("$NIX_BIN_REAL" "${NIX_EXTRA_FLAGS[@]}" flake archive --json "$ENV_DIR" | "$jq_package/bin/jq" --raw-output .path)
FLAKE_INSTALLABLE="path:${archived_env_flake_path}${FLAKE_OUTPUT_ATTRIBUTE}"

# now we pass through a lot of stuff for basic users and network to work. we mount the _sandbox_home to $HOME in the container, though,
# so that all user credentials, etc. are hidden, but things can be mounted by adding lines like
# "rw /home/user/.config -> /home/user/.config" to flake.sandbox file

bwrap_arguments=(
    --clearenv
    --share-net
    --unshare-pid
    --unshare-ipc
    --unshare-uts
    --die-with-parent

    --tmpfs /tmp
    --proc  /proc
    --dev   /dev

    --bind    "$SANDBOX_HOME_DIR"     "$HOME"
    --bind    "$PROJECT_DIR"          "$PROJECT_DIR"

    --ro-bind /etc/resolv.conf                   /etc/resolv.conf
    --ro-bind /etc/hosts                         /etc/hosts
    --ro-bind /etc/nsswitch.conf                 /etc/nsswitch.conf
    --ro-bind /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/ca-certificates.crt
    --ro-bind /nix/store                         /nix/store
    --ro-bind /etc/passwd                        /etc/passwd
    --ro-bind /etc/group                         /etc/group

    --symlink "$coreutils_package/bin/env" /usr/bin/env
    --symlink "$bash_package/bin/bash"     /bin/sh
    --symlink "$bash_package/bin/bash"     /bin/bash
    --symlink "$zsh_package/bin/zsh"       /bin/zsh
    --symlink "$NIX_BIN_REAL"              /usr/bin/nix
)

if [ -e /run/current-system ]; then
    bwrap_arguments+=(--ro-bind /nix/var/nix /nix/var/nix)
else
    bwrap_arguments+=(--bind /nix/var/nix /nix/var/nix)
fi
bwrap_arguments+=(--tmpfs /nix/var/nix/builds)

if [ -n "${XDG_RUNTIME_DIR:-}" ] && [ -n "${WAYLAND_DISPLAY:-}" ]; then
    bwrap_arguments+=(--bind "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY")
fi

# [ -S "${SSH_AUTH_SOCK:-}" ] && bwrap_arguments+=(--bind "$SSH_AUTH_SOCK" "$SSH_AUTH_SOCK" --setenv SSH_AUTH_SOCK "$SSH_AUTH_SOCK")

OPTIONAL_READ_ONLY_PATHS=(
    /etc/locale.conf
    /usr/lib/locale
    /usr/share/locale
    /run/current-system/sw/lib/locale
    /etc/localtime
    /etc/hostname
    /etc/machine-id
    /sys
    /usr/share/glvnd
    /etc/glvnd
    /run/opengl-driver
)
for optional_path in "${OPTIONAL_READ_ONLY_PATHS[@]}"; do
    bwrap_arguments+=(--ro-bind-try "$optional_path" "$optional_path")
done

[ -d /dev/dri ] && bwrap_arguments+=(--dev-bind /dev/dri /dev/dri)

[ -n "${DISPLAY:-}" ] && bwrap_arguments+=(--ro-bind-try /tmp/.X11-unix /tmp/.X11-unix)
XAUTH="${XAUTHORITY:-$HOME/.Xauthority}"
[ -f "$XAUTH" ] && bwrap_arguments+=(--ro-bind-try "$XAUTH" "$XAUTH")

if [ -f "$ENV_DIR/flake.sandbox" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
        [[ -z "$line" || "$line" == \#* ]] && continue
        mode="${line%% *}"
        rest="${line#* }"
        source_path="${rest%% -> *}"
        destination_path="${rest##* -> }"
        case "$mode" in
            ro) bwrap_arguments+=(--ro-bind "$source_path" "$destination_path") ;;
            rw) bwrap_arguments+=(--bind "$source_path" "$destination_path") ;;
            ln)
                if [[ "$rest" != *" -> "* ]]; then
                    echo "nix-develop-sandbox: warning: ln requires \"-> <linkpath>\". Ignoring line: \"$line\"" >&2
                else
                    bwrap_arguments+=(--symlink "$source_path" "$destination_path")
                fi
                ;;
            *) echo "nix-develop-sandbox: warning: ignoring unrecognized flake.sandbox line: \"$line\"" >&2 ;;
        esac
    done < "$ENV_DIR/flake.sandbox"
fi

warn_if_env_dir_is_writable_in_sandbox

PASSTHROUGH_ENVIRONMENT_VARIABLES=(
    LANG
    LANGUAGE
    LC_ALL
    LC_CTYPE
    LOCALE_ARCHIVE
    NIX_LOCALE_ARCHIVE
    LESSCHARSET
    DISPLAY
    XAUTHORITY
    WAYLAND_DISPLAY
    XDG_RUNTIME_DIR
)

: "${LANG:=C.UTF-8}"
[ -z "${LC_ALL:-}" ] && [ -z "${LC_CTYPE:-}" ] && LC_CTYPE="$LANG"
: "${LESSCHARSET:=utf-8}"

bwrap_arguments+=(
    --setenv HOME   "$HOME"
    --setenv SHELL  "/bin/$HOST_SHELL_PROGRAM_NAME"
    --setenv PATH   "/bin:/usr/bin"
    --setenv TMPDIR /tmp
    --setenv TERM   "${TERM:-xterm-256color}"
    --chdir  "$PWD"
)
for variable_name in "${PASSTHROUGH_ENVIRONMENT_VARIABLES[@]}"; do
    [ -n "${!variable_name:-}" ] && bwrap_arguments+=(--setenv "$variable_name" "${!variable_name}")
done

has_command_argument "$@" || set -- "$@" -c "$HOST_SHELL_PROGRAM_NAME"

"$keyutils_package/bin/keyctl" session - \
    bwrap "${bwrap_arguments[@]}" \
    "$NIX_BIN_REAL" "${NIX_EXTRA_FLAGS[@]}" develop "$FLAKE_INSTALLABLE" "$@"
