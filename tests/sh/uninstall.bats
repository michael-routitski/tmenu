#!/usr/bin/env bats

setup() {
  export HOME="${BATS_TEST_TMPDIR}/home"
  export TMENU_INSTALL_ROOT="${HOME}/install-root"
  export TMENU_TEST_SUDO_LOG="${BATS_TEST_TMPDIR}/sudo-calls"
  mkdir -p "$HOME" "$BATS_TEST_TMPDIR/bin"
  cat > "$BATS_TEST_TMPDIR/bin/sudo" <<'EOF'
#!/usr/bin/env bash
[[ "${1:-}" != "-A" ]] || exit 99
printf '%s\n' "$*" >> "$TMENU_TEST_SUDO_LOG"
printf 'sudo invoked: %s\n' "$*"
exec "$@"
EOF
  chmod +x "$BATS_TEST_TMPDIR/bin/sudo"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  SCRIPT_PATH="${BATS_TEST_DIRNAME}/../../uninstall.sh"
}

@test "uninstall.sh help documents both executable paths" {
  run bash "$SCRIPT_PATH" --help

  [ "$status" -eq 0 ]
  [[ "$output" == *"$TMENU_INSTALL_ROOT/bin/tmenu"* ]]
  [[ "$output" == *"$HOME/.local/bin/tmenu"* ]]
}

@test "uninstall removes global and local executables only" {
  global_executable="$TMENU_INSTALL_ROOT/bin/tmenu"
  local_executable="$HOME/.local/bin/tmenu"
  mkdir -p "$(dirname "$global_executable")" "$(dirname "$local_executable")"
  printf 'global\n' > "$global_executable"
  printf 'local\n' > "$local_executable"
  printf 'keep\n' > "$HOME/.local/bin/other-tool"

  run bash "$SCRIPT_PATH"

  [ "$status" -eq 0 ]
  [ ! -e "$global_executable" ]
  [ ! -e "$local_executable" ]
  [ -f "$HOME/.local/bin/other-tool" ]
  [[ "$output" == *"Removed: $global_executable"* ]]
  [[ "$output" == *"Removed: $local_executable"* ]]
  if [[ "$EUID" -ne 0 ]]; then
    [ -f "$TMENU_TEST_SUDO_LOG" ]
    [[ "$(cat "$TMENU_TEST_SUDO_LOG")" == "rm -f -- $global_executable" ]]
    expected_order="$(printf 'Elevated permissions are required to remove the system-wide tmenu executable.\nCommand to run with sudo: sudo rm -f -- %s\nsudo invoked: rm -f -- %s' "$global_executable" "$global_executable")"
    [[ "$output" == *"$expected_order"* ]]
  else
    [ ! -e "$TMENU_TEST_SUDO_LOG" ]
    [[ "$output" != *"Elevated permissions are required"* ]]
  fi
}

@test "uninstall succeeds when neither executable is installed" {
  run bash "$SCRIPT_PATH"

  [ "$status" -eq 0 ]
  [[ "$output" == *"Not installed: $TMENU_INSTALL_ROOT/bin/tmenu"* ]]
  [[ "$output" == *"Not installed: $HOME/.local/bin/tmenu"* ]]
  [[ "$output" != *"Elevated permissions are required"* ]]
  [ ! -e "$TMENU_TEST_SUDO_LOG" ]
}
