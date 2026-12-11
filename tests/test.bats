#!/usr/bin/env bats

# Bats is a testing framework for Bash
# Documentation https://bats-core.readthedocs.io/en/stable/
# Bats libraries documentation https://github.com/ztombol/bats-docs

setup() {
  set -eu -o pipefail

  # Override this variable for your add-on:
  export GITHUB_REPO=mxr576/ddev-pi-claude-code

  TEST_BREW_PREFIX="$(brew --prefix 2>/dev/null || true)"
  export BATS_LIB_PATH="${BATS_LIB_PATH}:${TEST_BREW_PREFIX}/lib:/usr/lib/bats"
  bats_load_library bats-assert
  bats_load_library bats-file
  bats_load_library bats-support

  export DIR="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." >/dev/null 2>&1 && pwd)"
  export PROJNAME="test-$(basename "${GITHUB_REPO}")"
  mkdir -p "${HOME}/tmp"
  export TESTDIR="$(mktemp -d "${HOME}/tmp/${PROJNAME}.XXXXXX")"
  export DDEV_NONINTERACTIVE=true
  export DDEV_NO_INSTRUMENTATION=true
  export CI=true
  ddev delete -Oy "${PROJNAME}" >/dev/null 2>&1 || true
  cd "${TESTDIR}"
  run ddev config --project-name="${PROJNAME}" --project-tld=ddev.site
  assert_success
  run ddev start -y
  assert_success
}

health_checks() {
  # Start profile-gated pi container
  run ddev start -y --profiles=pi
  assert_success

  # Check that claude binary is installed and executable
  run ddev exec -s pi claude --version
  assert_success

  # Check that pi-claude-code extension is installed in Pi
  run ddev exec -s pi pi list
  assert_success
  assert_output --partial "pi-claude-code"

  # Verify CLAUDE_CONFIG_DIR points to .ddev/pi/claude and is self-gitignored
  run ddev exec -s pi printenv CLAUDE_CONFIG_DIR
  assert_success
  assert_output "/var/www/html/.ddev/pi/claude"
  assert_file_exist .ddev/pi/claude/.gitignore
  run grep -qx '\*' .ddev/pi/claude/.gitignore
  assert_success

  # Verify telemetry and auto-updater environment variables
  run ddev exec -s pi printenv DISABLE_TELEMETRY
  assert_success
  assert_output "1"

  run ddev exec -s pi printenv CLAUDE_CODE_ENABLE_TELEMETRY
  assert_success
  assert_output "0"

  run ddev exec -s pi printenv DISABLE_AUTOUPDATER
  assert_success
  assert_output "1"
}

teardown() {
  set -eu -o pipefail
  ddev delete -Oy "${PROJNAME}" >/dev/null 2>&1
  if [ -n "${GITHUB_ENV:-}" ]; then
    [ -e "${GITHUB_ENV:-}" ] && echo "TESTDIR=${HOME}/tmp/${PROJNAME}" >> "${GITHUB_ENV}"
  else
    [ "${TESTDIR}" != "" ] && rm -rf "${TESTDIR}"
  fi
}

@test "install from directory" {
  set -eu -o pipefail
  echo "# ddev add-on get ${DIR} with project ${PROJNAME} in $(pwd)" >&3
  run ddev add-on get "${DIR}"
  assert_success
  run ddev restart -y
  assert_success
  health_checks
}

@test "version pinning via PI_CLAUDE_CODE_VERSION" {
  set -eu -o pipefail
  echo "# ddev add-on get ${DIR} with version pinning in $(pwd)" >&3
  run ddev add-on get "${DIR}"
  assert_success

  # Pin specific valid version in .ddev/.env.pi (the env file for the pi service)
  echo 'PI_CLAUDE_CODE_VERSION="2.1.322"' >> .ddev/.env.pi

  run ddev restart -y
  assert_success
  run ddev start -y --profiles=pi
  assert_success

  # Verify environment variable inside container
  run ddev exec -s pi printenv PI_CLAUDE_CODE_VERSION
  assert_success
  assert_output "2.1.322"

  # Verify installed binary version
  run ddev exec -s pi claude --version
  assert_success
  assert_output --partial "2.1.322"
}

# bats test_tags=release
@test "install from release" {
  set -eu -o pipefail
  echo "# ddev add-on get ${GITHUB_REPO} with project ${PROJNAME} in $(pwd)" >&3
  run ddev add-on get "${GITHUB_REPO}"
  assert_success
  run ddev restart -y
  assert_success
  health_checks
}
