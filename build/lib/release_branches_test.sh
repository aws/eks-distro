#!/usr/bin/env bash
# Copyright Amazon.com Inc. or its affiliates. All Rights Reserved.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

set -euo pipefail
shopt -s inherit_errexit

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
source "${REPO_ROOT}/build/lib/release_pr.sh"

TEST_REPO=$(mktemp -d)
trap 'rm -rf "${TEST_REPO}"' EXIT
FAILURES=0
AWS_EXIT_CODE=0
CLUSTER_VERSIONS=""

function aws() {
    [ "${AWS_EXIT_CODE}" -eq 0 ] || return "${AWS_EXIT_CODE}"
    echo "${CLUSTER_VERSIONS}"
}

function commit_branches() {
    printf "%b" "$1" > "${TEST_REPO}/${RELEASE_PR_AUTOMATED_BRANCHES_FILE}"
    git -C "${TEST_REPO}" add .
    git -C "${TEST_REPO}" -c user.name=test -c user.email=test@example.com commit -q -m test
}

function check() {
    local -r name="$1"
    local -r want_status="$2"
    local -r want_output="$3"
    local -r list_function="$4"
    local output status
    set +e
    output=$(set -e; cd "${TEST_REPO}"; "${list_function}" HEAD 2> /dev/null)
    status=$?
    set -e
    output=$(xargs <<< "${output}")
    if [ "${status}" -ne "${want_status}" ] || { [ "${status}" -eq 0 ] && [ "${output}" != "${want_output}" ]; }; then
        echo "FAIL: ${name}: got status ${status} and '${output}'"
        FAILURES=$(( FAILURES + 1 ))
    else
        echo "PASS: ${name}"
    fi
}

git init -q "${TEST_REPO}"
mkdir "${TEST_REPO}/release"

commit_branches "1-31\n1-32\n"
CLUSTER_VERSIONS=$'1.38\t2099-03-26T00:00:00+00:00\n1.32\t2099-03-23T00:00:00+00:00\n1.31\t2020-11-26T00:00:00+00:00'
check "skips ended branch and unlisted new version" 0 "1-32" release_pr::supported_automated_branches
check "docs list keeps ended branch" 0 "1-31 1-32" release_pr::automated_branches

CLUSTER_VERSIONS=$'1.32\t2020-03-23T00:00:00+00:00\n1.31\t2020-11-26T00:00:00+00:00'
check "prints nothing when every branch ended" 0 "" release_pr::supported_automated_branches

CLUSTER_VERSIONS=$'1.32\t2099-03-23T00:00:00+00:00'
check "fails when EKS omits a listed branch" 1 "" release_pr::supported_automated_branches

CLUSTER_VERSIONS=$'1.32\t2099-03-23T00:00:00+00:00\n1.31\tNone'
check "fails when a listed branch has no end date" 1 "" release_pr::supported_automated_branches

AWS_EXIT_CODE=254
check "fails when the EKS call fails" 254 "" release_pr::supported_automated_branches
AWS_EXIT_CODE=0

commit_branches "1-32 1-33\n"
check "fails on malformed branch list" 1 "" release_pr::automated_branches
commit_branches ""
check "fails on empty branch list" 1 "" release_pr::automated_branches

AUTOMATED=$(cat "${REPO_ROOT}/${RELEASE_PR_AUTOMATED_BRANCHES_FILE}")
UNSUPPORTED=$(grep -vxFf "${REPO_ROOT}/release/SUPPORTED_RELEASE_BRANCHES" <<< "${AUTOMATED}" || true)
if [ -n "${UNSUPPORTED}" ]; then
    echo "FAIL: not in release/SUPPORTED_RELEASE_BRANCHES: $(xargs <<< "${UNSUPPORTED}")"
    FAILURES=$(( FAILURES + 1 ))
else
    echo "PASS: every automated branch is supported"
fi

[ "${FAILURES}" -eq 0 ]
