#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

readonly SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
readonly TMENU_SCRIPT="${SCRIPT_DIR}/src/sh/tmenu.sh"
readonly TMENU_MAN_PAGE="${SCRIPT_DIR}/src/sh/tmenu.1"
readonly INSTALL_MENU="${SCRIPT_DIR}/install.menu.json"
readonly GLOBAL_INSTALL_ROOT="${TMENU_INSTALL_ROOT:-/usr/local}"

readonly SUCCESS_STATUS=0
readonly RUNTIME_ERROR_STATUS=1
readonly INVALID_ARGUMENT_STATUS=2
readonly ANSI_GREEN_PREFIX=$'\e[32m'
readonly ANSI_RESET=$'\e[0m'
readonly SIMPLE_DEFAULT_CONFIG="${SCRIPT_DIR}/src/sh/tmenu.default.json"

show_help() {
  cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Interactively select a bundled tool and install it system-wide on this Linux machine.

Options:
  -n, --dry-run      Print the selected install command without executing it
  --local            Install for the current user (default)
  --global           Install for all users
  -h, --help         Show this help message and exit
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
  return "$RUNTIME_ERROR_STATUS"
}

install_selected_tool() {
  local menu_mode="$1"
  local location_mode="${TMENU_INSTALL_MODE:-global}"
  local install_root="${TMENU_INSTALL_ROOT:-$GLOBAL_INSTALL_ROOT}"
  local install_bin_dir="${install_root%/}/bin"
  local install_man_dir="${install_root%/}/share/man/man1"

  if [[ "$menu_mode" != "simple" && "$menu_mode" != "aliases" ]]; then
    printf "Error: Invalid install mode '%s'.\n" "$menu_mode" >&2
    return "$INVALID_ARGUMENT_STATUS"
  fi

  if [[ "$location_mode" != "local" && "$location_mode" != "global" ]]; then
    printf "Error: Invalid installation location '%s'.\n" "$location_mode" >&2
    return "$INVALID_ARGUMENT_STATUS"
  fi

  if [[ -z "${HOME:-}" ]]; then
    printf "Error: HOME is not set.\n" >&2
    return "$RUNTIME_ERROR_STATUS"
  fi

  if ! command -v install >/dev/null 2>&1; then
    printf "Error: Missing required dependency 'install'.\n" >&2
    return "$INVALID_ARGUMENT_STATUS"
  fi
  if [[ "$location_mode" == "global" && "$EUID" -ne 0 ]] && ! command -v sudo >/dev/null 2>&1; then
    printf "Error: Missing required dependency 'sudo'.\n" >&2
    return "$INVALID_ARGUMENT_STATUS"
  fi

  if [[ "${TMENU_INSTALL_DRY_RUN:-false}" == true ]]; then
    if [[ "$location_mode" == "global" && "$EUID" -ne 0 ]]; then
      printf '[dry-run] sudo install -D -m 755 %s %s\n' "$TMENU_SCRIPT" "${install_bin_dir}/tmenu"
      printf '[dry-run] sudo install -D -m 644 %s %s\n' "$TMENU_MAN_PAGE" "${install_man_dir}/tmenu.1"
    else
      printf '[dry-run] install -D -m 755 %s %s\n' "$TMENU_SCRIPT" "${install_bin_dir}/tmenu"
      printf '[dry-run] install -D -m 644 %s %s\n' "$TMENU_MAN_PAGE" "${install_man_dir}/tmenu.1"
    fi
    return "$SUCCESS_STATUS"
  fi

  if [[ "$location_mode" == "global" && "$EUID" -ne 0 ]]; then
    if ! sudo install -D -m 755 "$TMENU_SCRIPT" "${install_bin_dir}/tmenu"; then
      printf "Error: Failed to install tmenu to %s.\n" "${install_bin_dir}/tmenu" >&2
      return "$RUNTIME_ERROR_STATUS"
    fi
    if ! sudo install -D -m 644 "$TMENU_MAN_PAGE" "${install_man_dir}/tmenu.1"; then
      printf "Error: Failed to install the tmenu man page to %s.\n" "${install_man_dir}/tmenu.1" >&2
      return "$RUNTIME_ERROR_STATUS"
    fi
  else
    if ! install -D -m 755 "$TMENU_SCRIPT" "${install_bin_dir}/tmenu"; then
      printf "Error: Failed to install tmenu to %s.\n" "${install_bin_dir}/tmenu" >&2
      return "$RUNTIME_ERROR_STATUS"
    fi
    if ! install -D -m 644 "$TMENU_MAN_PAGE" "${install_man_dir}/tmenu.1"; then
      printf "Error: Failed to install the tmenu man page to %s.\n" "${install_man_dir}/tmenu.1" >&2
      return "$RUNTIME_ERROR_STATUS"
    fi
  fi

  mkdir -p -- "${HOME}/.tmenu"
  printf '%s\n' "$menu_mode" > "${HOME}/.tmenu/.tmenu-install-status"
}

if [[ "${1:-}" == "--install-selected" ]]; then
  if [[ $# -ne 2 ]]; then
    printf "Error: Internal install mode requires a selection.\n" >&2
    exit "$INVALID_ARGUMENT_STATUS"
  fi
  install_selected_tool "$2"
  exit $?
fi

dry_run=false
location_mode=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    -n|--dry-run)
      dry_run=true
      shift
      ;;
    --local|--global)
      requested_mode="${1#--}"
      if [[ -n "$location_mode" && "$location_mode" != "$requested_mode" ]]; then
        printf 'Error: --local and --global cannot be used together.\n' >&2
        exit "$INVALID_ARGUMENT_STATUS"
      fi
      location_mode="$requested_mode"
      shift
      ;;
    -h|--help)
      show_help
      exit "$SUCCESS_STATUS"
      ;;
    -*)
      printf "Error: Unknown option '%s'. Run '%s --help' for usage.\n" "$1" "$(basename "$0")" >&2
      exit "$INVALID_ARGUMENT_STATUS"
      ;;
    *)
      printf "Error: Unexpected argument '%s'. Run '%s --help' for usage.\n" "$1" "$(basename "$0")" >&2
      exit "$INVALID_ARGUMENT_STATUS"
      ;;
  esac
done

for dependency in bash mkdir cp readlink rm; do
  if ! command -v "$dependency" >/dev/null 2>&1; then
    printf "Error: Missing required dependency '%s'.\n" "$dependency" >&2
    exit "$INVALID_ARGUMENT_STATUS"
  fi
done

if [[ ! -f "$TMENU_SCRIPT" || ! -r "$TMENU_SCRIPT" ]]; then
  printf "Error: tmenu implementation not found or unreadable: %s\n" "$TMENU_SCRIPT" >&2
  exit "$RUNTIME_ERROR_STATUS"
fi

if [[ ! -f "$INSTALL_MENU" || ! -r "$INSTALL_MENU" ]]; then
  printf "Error: Installer menu not found or unreadable: %s\n" "$INSTALL_MENU" >&2
  exit "$RUNTIME_ERROR_STATUS"
fi

INVOKING_HOME="$(resolve_invoking_home)" || exit "$RUNTIME_ERROR_STATUS"

if [[ -z "$location_mode" ]]; then
  local_install_path="${INVOKING_HOME}/.local/bin/tmenu"
  global_install_path="${GLOBAL_INSTALL_ROOT%/}/bin/tmenu"
  while true; do
    printf '\n[1] Local-only install in %s (Default / Enter)\n' "$local_install_path"
    printf '[2] Install globally in %s\n' "$global_install_path"
    printf 'Choose 1 or 2 [1]: '

    choice=""
    if [[ -r /dev/tty ]]; then
      if ! read -r -n 1 choice 2>/dev/null < /dev/tty; then
        read -r -n 1 choice || true
      fi
    else
      read -r -n 1 choice || true
    fi
    printf '\n'

    case "$choice" in
      ""|"1")
        location_mode="local"
        break
        ;;
      "2")
        location_mode="global"
        break
        ;;
      *)
        printf 'Invalid choice: %s\n' "$choice"
        ;;
    esac
  done
fi

if [[ "$EUID" -eq 0 && -n "${SUDO_USER:-}" && "$SUDO_USER" != "root" ]]; then
  if ! command -v runuser >/dev/null 2>&1; then
    printf 'Error: unable to switch the install back to user %s.\n' "$SUDO_USER" >&2
    exit "$RUNTIME_ERROR_STATUS"
  fi
  relaunch_args=("--${location_mode}")
  if [[ "$dry_run" == true ]]; then
    relaunch_args+=("--dry-run")
  fi
  exec runuser -u "$SUDO_USER" -- \
    env HOME="$INVOKING_HOME" TMENU_INSTALL_ROOT="$GLOBAL_INSTALL_ROOT" \
    "$SCRIPT_DIR/install.sh" \
    "${relaunch_args[@]}"
fi

export HOME="$INVOKING_HOME"
if [[ "$location_mode" == "local" ]]; then
  export TMENU_INSTALL_ROOT="${INVOKING_HOME}/.local"
else
  export TMENU_INSTALL_ROOT="$GLOBAL_INSTALL_ROOT"
fi
export TMENU_INSTALL_MODE="$location_mode"

readonly INSTALL_ROOT="$TMENU_INSTALL_ROOT"
readonly INSTALL_BIN_DIR="${INSTALL_ROOT%/}/bin"
readonly TMENU_CONFIG_DIR="${INVOKING_HOME}/.tmenu"
mkdir -p -- "$TMENU_CONFIG_DIR"
readonly DEFAULT_CONFIG="${TMENU_CONFIG_DIR}/tmenu.default.json"

printf 'Select the tool to install\n' >&2

cd "$SCRIPT_DIR"

if [[ "$dry_run" == true ]]; then
  TMENU_INSTALL_DRY_RUN=true bash "$TMENU_SCRIPT" "$INSTALL_MENU"
  exit $?
fi

readonly INSTALL_STATUS_MARKER="${HOME}/.tmenu/.tmenu-install-status"
rm -f -- "$INSTALL_STATUS_MARKER"

if bash "$TMENU_SCRIPT" "$INSTALL_MENU"; then
  menu_status="$SUCCESS_STATUS"
else
  menu_status=$?
fi

if [[ "$menu_status" -ne "$SUCCESS_STATUS" ]]; then
  rm -f -- "$INSTALL_STATUS_MARKER"
  exit "$menu_status"
fi

if [[ ! -f "$INSTALL_STATUS_MARKER" ]]; then
  exit "$SUCCESS_STATUS"
fi

install_mode="$(cat -- "$INSTALL_STATUS_MARKER")"
rm -f -- "$INSTALL_STATUS_MARKER"

if [[ ! -e "$DEFAULT_CONFIG" && "$install_mode" == "simple" ]]; then
  cp -p -- "$SIMPLE_DEFAULT_CONFIG" "$DEFAULT_CONFIG"
elif [[ ! -e "$DEFAULT_CONFIG" && "$install_mode" == "aliases" ]]; then
  : > "$DEFAULT_CONFIG"
  printf '[\n' >> "$DEFAULT_CONFIG"

  alias_count=0
  declare -A generated_aliases=()
  for alias_file in "${HOME}/.bashrc" "${HOME}/.bash_aliases"; do
    [[ -f "$alias_file" && -r "$alias_file" ]] || continue
    while IFS= read -r line || [[ -n "$line" ]]; do
      line="${line#"${line%%[![:space:]]*}"}"
      [[ "$line" == alias\ * ]] || continue

      alias_definition="${line#alias }"
      alias_name="${alias_definition%%=*}"
      alias_value="${alias_definition#*=}"
      alias_name="${alias_name//[[:space:]]/}"
      [[ -n "$alias_name" && "$alias_value" != "$alias_definition" ]] || continue
      [[ "$alias_name" =~ ^[A-Za-z_][A-Za-z0-9_-]*$ ]] || continue
      [[ -z "${generated_aliases[$alias_name]+x}" ]] || continue
      generated_aliases[$alias_name]=1

      if [[ "$alias_value" =~ ^\'(.*)\'$ ]]; then
        alias_value="${BASH_REMATCH[1]}"
      elif [[ "$alias_value" =~ ^\"(.*)\"$ ]]; then
        alias_value="${BASH_REMATCH[1]}"
      fi

      alias_value="${alias_value//\\\\/\\}"
      alias_value="${alias_value//\"/\\\"}"

      if [[ "$alias_count" -gt 0 ]]; then
        printf ',\n' >> "$DEFAULT_CONFIG"
      fi
      printf '  { "name": "%s", "run": "%s", "confirm": false }' \
        "$alias_name" "$alias_value" >> "$DEFAULT_CONFIG"
      alias_count=$((alias_count + 1))
    done < "$alias_file"
  done

  printf '\n]\n' >> "$DEFAULT_CONFIG"
fi

readonly INSTALLED_EXECUTABLE="${INSTALL_BIN_DIR}/tmenu"
printf "${ANSI_GREEN_PREFIX}tmenu is installed successfully in %s${ANSI_RESET}\n" "$INSTALLED_EXECUTABLE"
printf 'Usage instructions:\n\n'
"${INSTALLED_EXECUTABLE}" --help
