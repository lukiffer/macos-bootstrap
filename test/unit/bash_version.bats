#!/usr/bin/env bats
# Each test runs in its own subshell, so exports in a test do not leak (SC2030, SC2031). Single quotes hold code for
# stubs and fake modules (SC2016).
# shellcheck disable=SC2016,SC2030,SC2031

load test_helper

@test "the tests run with the expected bash" {
  if [ -z "$MACOSBS_TEST_EXPECTED_BASH_VERSION" ]; then
    skip "MACOSBS_TEST_EXPECTED_BASH_VERSION is not set (it is on macOS)"
  fi
  [ "${BASH_VERSINFO[0]}" == "$MACOSBS_TEST_EXPECTED_BASH_VERSION" ]
  run bash -c 'echo "${BASH_VERSINFO[0]}"'
  [ "$output" == "$MACOSBS_TEST_EXPECTED_BASH_VERSION" ]
}
