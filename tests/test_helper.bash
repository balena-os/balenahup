#!/bin/bash

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "${TESTS_DIR}")"

load "${TESTS_DIR}/test_helper/bats-support/load"
load "${TESTS_DIR}/test_helper/bats-assert/load"

# Helper functions for running tests.
# 
# The 'run_..." functions below run a test. Typically the command looks like below,
# where 'run' is a bats function to run a command.
# https://bats-core.readthedocs.io/en/stable/writing-tests.html#run-test-other-commands
#
# The basic idea for a test function is to run the list of commands passed to
# 'bash -c' as a sort of pseudo-command for the bats 'run' function. The actual
# test is to run the function at the end of the list, which has been sourced from
# the upgrade script.
#
# We disable shellcheck SC2016 about single quotes disabling expansion of expressions.
# The single quotes are required to delay expansion until actually running the
# test for the HUP script function.
#
#   # shellcheck disable=SC2016
#   run env \
#      bash -c '
#          set -o errexit
#          set -o pipefail
#          BALENAHUP_LIB_ONLY=1
#          source "$1"
#          version_scheme "$2"
#      ' _ "${REPO_ROOT}/upgrade-2.x.sh" "${version}"
#
# The environment for the function is setup as as needed for a particular test.
# The 'BALENAHUP_LIB_ONLY=1' variable instructs the upgrade script to exit after
# it reads the functions but before it starts the main portion of the script.

#######################################
# Read a global from the script under test, so a test can assert against a
# configured value without restating it.
# Arguments:
#   name: variable to read
# Returns:
#   1 if the variable is unset or empty. Callers must check, since bats' fail
#   would be swallowed by the command substitution this is called from.
#######################################
script_global() {
    local name="$1"
    local value

    value=$(bash -c '
        BALENAHUP_LIB_ONLY=1
        # shellcheck disable=SC1090
        source "$1"
        echo "${!2}"
    ' _ "${REPO_ROOT}/upgrade-2.x.sh" "${name}")

    echo "${value}"
    test -n "${value}"
}

#######################################
# Run _fetch_supervisor_version against a fixture directory.
#
# Arguments:
#   fixture: directory name under tests/fixtures/device-supervisor
#######################################
run_fetch_supervisor_version() {
    local fixture="$1"

    CURL_LOG="${BATS_TEST_TMPDIR}/curl.log"
    FIXTURES_DIR="${TESTS_DIR}/fixtures/device-supervisor"
    STUBS_DIR="${TESTS_DIR}/stubs/device-supervisor"

    # shellcheck disable=SC2016
    run env \
        FIXTURE_DIR="${FIXTURES_DIR}/${fixture}" \
        CURL_LOG="${CURL_LOG}" \
        PATH="${STUBS_DIR}:${PATH}" \
        bash -c '
            set -o errexit
            set -o pipefail
            BALENAHUP_LIB_ONLY=1
            source "$1"
            CURL=curl
            TMPCRT=/dev/null
            APIKEY=deadbeef
            API_ENDPOINT=https://api.balena-cloud.com
            _fetch_supervisor_version
        ' _ "${REPO_ROOT}/upgrade-2.x.sh"
}

#######################################
# Run get_image_location against a fixture directory.
#
# Arguments:
#   fixture: directory name under tests/fixtures/releases
#   version: target version to query for, defaults to 2.85.0
#######################################
run_get_image_location() {
    local fixture="$1"
    local version="${2:-2.85.0}"

    FIXTURES_DIR="${TESTS_DIR}/fixtures/releases"
    STUBS_DIR="${TESTS_DIR}/stubs/releases"
    CURL_LOG="${BATS_TEST_TMPDIR}/curl.log"

    # shellcheck disable=SC2016
    run env \
        FIXTURE_DIR="${FIXTURES_DIR}/${fixture}" \
        CURL_LOG="${CURL_LOG}" \
        PATH="${STUBS_DIR}:${PATH}" \
        bash -c '
            set -o errexit
            set -o pipefail
            BALENAHUP_LIB_ONLY=1
            source "$1"
            CURL=curl
            TMPCRT=/dev/null
            APIKEY=deadbeef
            API_ENDPOINT=https://api.balena-cloud.com
            SLUG=raspberrypi4-64
            get_image_location "$2"
        ' _ "${REPO_ROOT}/upgrade-2.x.sh" "${version}"
}

#######################################
# Run persistent_logging_config_var against a fixture directory, with the
# errtrace and ERR trap the main script has in place, and tested in an if
# statement as upgrade_supervisor does. Prints "returned <status>" last. Works
# on a config.json at boot/config.json in the test's temporary directory, which
# is created unless the test has already written one.
#
# Arguments:
#   fixture: directory name under tests/fixtures/config-vars
#######################################
run_persistent_logging_config_var() {
    local fixture="$1"

    FIXTURES_DIR="${TESTS_DIR}/fixtures/config-vars"
    STUBS_DIR="${TESTS_DIR}/stubs/config-vars"
    CURL_LOG="${BATS_TEST_TMPDIR}/curl.log"
    CONFIGJSON="${BATS_TEST_TMPDIR}/boot/config.json"
    if [ ! -e "${CONFIGJSON}" ]; then
        mkdir -p "$(dirname "${CONFIGJSON}")"
        echo '{"uuid":"0123456789abcdef0123456789abcdef","persistentLogging":""}' > "${CONFIGJSON}"
    fi

    # shellcheck disable=SC2016
    run env \
        FIXTURE_DIR="${FIXTURES_DIR}/${fixture}" \
        CURL_LOG="${CURL_LOG}" \
        PATH="${STUBS_DIR}:${PATH}" \
        bash -c '
            set -o errexit
            set -E
            set -o pipefail
            BALENAHUP_LIB_ONLY=1
            source "$1"
            CURL=curl
            TMPCRT=/dev/null
            APIKEY=deadbeef
            UUID=0123456789abcdef0123456789abcdef
            API_ENDPOINT=https://api.balena-cloud.com
            CONFIGJSON="$2"
            _err_handler() { log ERROR "Interrupted on error"; }
            trap _err_handler ERR
            if persistent_logging_config_var; then
                echo "returned 0"
            else
                echo "returned $?"
            fi
        ' _ "${REPO_ROOT}/upgrade-2.x.sh" "${CONFIGJSON}"
}

#######################################
# Run function version_scheme.
#
# Arguments:
#   version: OS version to test
#######################################
run_version_scheme() {
    local version="${1}"

    # shellcheck disable=SC2016
    run env \
        bash -c '
            set -o errexit
            set -o pipefail
            BALENAHUP_LIB_ONLY=1
            source "$1"
            version_scheme "$2"
        ' _ "${REPO_ROOT}/upgrade-2.x.sh" "${version}"
}

#######################################
# Run a function from upgrade-takeover.sh at the top level of a shell with the
# errexit, errtrace and ERR trap the script sets up, as its main body would.
# Prints "done" last if the function returned.
# Globals:
#   TAKEOVER_STUBS: optional directory to put first on PATH
# Arguments:
#   function: function to run, followed by its arguments
#######################################
run_takeover_function() {
    # shellcheck disable=SC2016
    run env \
        PATH="${TAKEOVER_STUBS:+${TAKEOVER_STUBS}:}${PATH}" \
        bash -c '
            set -o errexit
            set -E
            set -o pipefail
            BALENAHUP_LIB_ONLY=1
            source "$1"
            shift
            _err_handler() { log ERROR "Interrupted on error"; }
            trap _err_handler ERR
            "$@"
            echo "done"
        ' _ "${REPO_ROOT}/upgrade-takeover.sh" "$@"
}
