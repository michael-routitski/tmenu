#!/usr/bin/env bash
set -euo pipefail

readonly SUCCESS_STATUS=0
readonly ERROR_STATUS=1
readonly INVALID_ARGUMENT_STATUS=2
readonly GLOBAL_INSTALL_ROOT="${TMENU_INSTALL_ROOT:-/usr/local}"

show_help() {
  cat <<EOF
Usage: $(basename "$0")

Remove tmenu executables from:
  ${GLOBAL_INSTALL_ROOT%/}/bin/tmenu
  \$HOME/.local/bin/tmenu

Set TMENU_INSTALL_ROOT to remove a global install from a custom prefix.
EOF
}

resolve_invoking_home() {
  if [[ -n "${SUDO_USER:-}" && "$SUDO_USER" != "root" ]] && command -v getent >/dev/null 2>&1; then
    local invoking_home=""
    invoking_home="$(getent passwd "$SUDO_USER" | cut -d: -f6)" || true
    if [[ -n "$invoking_home" ]]; then
      printf '%s\n' "$invoking_home"
      return "$SUCCESS_STATUS"
    fi
  fi

  if [[ -n "${SUDO_UID:-}" && "$SUDO_UID" != "0" ]] && command -v getent >/dev/null 2>&1; then
    local invoking_home=""
    invoking_home="$(getent passwd "$SUDO_UID" | cut -d: -f6)" || true
    if [[ -n "$invoking_home" ]]; then
      printf '%s\n' "$invoking_home"
      return "$SUCCESS_STATUS"
    fi
  fi

  if [[ -n "${HOME:-}" ]]; then
    printf '%s\n' "$HOME"
    return "$SUCCESS_STATUS"
  fi

  printf 'Error: unable to determine the invoking user HOME directory.\n' >&2
  return "$ERROR_STATUS"
}

remove_executable() {
  local target="$1"
  local requires_elevation="$2"

  if [[ ! -e "$target" && ! -L "$target" ]]; then
    printf 'Not installed: %s\n' "$target"
    return "$SUCCESS_STATUS"
  fi

  if [[ "$requires_elevation" == true && "$EUID" -ne 0 ]]; then
    if ! command -v sudo >/dev/null 2>&1; then
      printf "Error: Missing required dependency 'sudo' to remove %s.\n" "$target" >&2
      return "$ERROR_STATUS"
    fi
    printf 'Elevated permissions are required to remove the system-wide tmenu executable.\n'
    printf 'Command to run with sudo: sudo rm -f -- %q\n' "$target"
    if ! sudo rm -f -- "$target"; then
      printf 'Error: Failed to remove %s.\n' "$target" >&2
      return "$ERROR_STATUS"
    fi
  elif ! rm -f -- "$target"; then
    printf 'Error: Failed to remove %s.\n' "$target" >&2
    return "$ERROR_STATUS"
  fi

  printf 'Removed: %s\n' "$target"
}

if [[ $# -gt 0 ]]; then
  if [[ $# -eq 1 && "$1" == "--help" ]]; then
    show_help
    exit "$SUCCESS_STATUS"
  fi
  printf "Error: Unexpected argument '%s'. Run '%s --help' for usage.\n" "$1" "$(basename "$0")" >&2
  exit "$INVALID_ARGUMENT_STATUS"
fi

invoking_home="$(resolve_invoking_home)" || exit "$ERROR_STATUS"
global_executable="${GLOBAL_INSTALL_ROOT%/}/bin/tmenu"
local_executable="${invoking_home}/.local/bin/tmenu"

remove_executable "$global_executable" true
remove_executable "$local_executable" false
