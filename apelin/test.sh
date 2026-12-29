#!/bin/bash
# Run from the project root with bash apelin/test.sh; no device installation.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
work=$(mktemp -d apelin/.test.XXXXXX)
trap 'rm -rf -- "${work:?}"' EXIT
# Keep compiler paths relative for vroot; get the kernel cwd inside the test binary.
export TMPDIR="${work:?}/"
export VE_TEST_DIRECTORY="$work/state"
mkdir -p "$VE_TEST_DIRECTORY" "$work/tests" "$work/scripts" "$work/tmp"

compile() {
    local out=$work/$1
    shift
    clang -arch arm64 -Wall -Wextra -Wno-unused-variable "$@" -framework Foundation -o "${out:?}"
    ldid -Sapelin/Tool.entitlements "$out"
}
# Exercise the device's real BBBulletin getters without publishing to SpringBoard.
compile bulletin -fobjc-arc -Iapelin/include -Fapelin/stubs -framework UIKit \
    apelin/BulletinTest.m Manager/Log.m Utils/DateUtil.m
"$work/bulletin"
# The original replay fixture uses manual retain/release, unlike the ARC products.
compile replay -Wno-objc-property-no-attribute tests/notification-replay-test.m
"$work/replay" --record "$work/history.json"
"$work/replay" --verify "$work/history.json"
compile ai -fobjc-arc -fblocks -DVE_HOST_TEST=1 -Wno-unused-parameter -Wno-incomplete-implementation \
    tests/ai-filter-test.m Manager/{VEAIStore,VEAIPolicy,VEAIGate,VEAIClient,VEAPILog,VEAIManager}.m
"$work/ai" --unit
"$work/ai" --write-ai & ai=$!
"$work/ai" --write-correction & correction=$!
result=0
wait "$ai" || result=1
wait "$correction" || result=1
(( result == 0 )) || exit 1
"$work/ai" --verify-concurrency
"$work/ai" --manager
compile settings -fobjc-arc apelin/SettingsTest.m
"$work/settings"

bash tests/relaxin-support-contract-test.sh
# The host fixtures assume /bin/{sh,bash}, /tmp and a desktop PATH. Adapt only
# temporary copies, preserving all assertions. The installer runs under Bash with
# its exported mock; fail closed if Bash did not import that function.
sed '1a type -t sshpass | grep -qx function || exit 126' install-to-device.sh > "${work:?}/install-to-device.sh"
cp scripts/resolve-bootstrap-command.sh "${work:?}/scripts/"
for test in resolve-bootstrap-command-test.sh install-to-device-test.sh; do
    sed -e 's|mktemp -d /tmp/|mktemp -d "$REPOSITORY_ROOT/tmp"/|g' \
        -e 's|rm -rf "$TEST_DIRECTORY"|rm -rf "${TEST_DIRECTORY:?}"|g' \
        -e 's|"$RESOLVER" |sh "$RESOLVER" |g' \
        -e 's|PATH="/usr/bin:/bin" "$TEST_DIRECTORY/install-to-device.sh"|bash "$TEST_DIRECTORY/install-to-device.sh"|g' \
        -e 's|PATH="/usr/bin:/bin" \\$|bash \\|' \
        -e 's|/usr/bin:/bin|$PATH|g' \
        "tests/${test:?}" > "${work:?}/tests/${test:?}"
    bash "$work/tests/$test"
done
echo 'Ve on-device regression tests passed'
