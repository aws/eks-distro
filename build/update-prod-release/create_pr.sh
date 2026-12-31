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

echo "===== Starting ${BASH_SOURCE[0]} ====="

SCRIPT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(cd "${SCRIPT_ROOT}/../.." && pwd -P)"

source "${REPO_ROOT}/build/lib/common.sh"
source "${REPO_ROOT}/build/lib/release_pr.sh"

MAIN_BRANCH="${PULL_BASE_REF:-main}"
PR_BRANCH="prod-release-${MAIN_BRANCH}"
DRY_RUN="${DRY_RUN:-false}"

# Prints CoreDNS files, shared or owned by this branch, that changed between the dev release commit and ref.
function changed_coredns_files() {
    local -r dev_commit="$1"
    local -r ref="$2"
    local -r release_branch="$3"
    local -r ignored='(^|/)([A-Z_]*ATTRIBUTION\.txt|CHECKSUMS|Help\.mk|go\.mod|go\.sum)$|\.md$'
    git diff --name-only "${dev_commit}" "${ref}" -- projects/coredns/coredns/ ":(exclude,glob)projects/coredns/coredns/1-*/**" \
        | grep -vE "${ignored}" || true
    git diff --name-only "${dev_commit}" "${ref}" -- "projects/coredns/coredns/${release_branch}/" \
        | grep -vE "${ignored}" || true
}

# Prints the reason a branch cannot be prod released from ref, or nothing when it can.
function prod_blocker() {
    local -r ref="$1"
    local -r release_branch="$2"
    local -r dev_commit="$3"

    local dev_state build_state coredns_files
    dev_state=$(release_pr::job_state "${dev_commit}" "dev-release-${release_branch}-postsubmit")
    build_state=$(release_pr::job_state "${dev_commit}" "build-${release_branch}-postsubmit")
    if [ "${dev_state}" != "success" ] || [ "${build_state}" != "success" ]; then
        echo "the dev release commit ${dev_commit:0:12} has dev-release ${dev_state} and build ${build_state}"
        return 0
    fi

    coredns_files=$(changed_coredns_files "${dev_commit}" "${ref}" "${release_branch}")
    if [ -n "${coredns_files}" ]; then
        echo "CoreDNS changed after the dev release. Cut a new dev release first ($(release_pr::join ", " ${coredns_files}))"
        return 0
    fi
}

function release_key() {
    local entries=()
    local i
    for i in "${!BRANCHES[@]}"; do
        entries+=("${BRANCHES[$i]} ${PROD_RELEASES[$i]} ${PLATFORM_VERSIONS[$i]}")
    done
    echo "release-pr-key: $(release_pr::join ", " "${entries[@]}")"
}

function pr_body() {
    printf "Cuts prod releases from dev releases that passed their dev release and build postsubmits.\n\n"
    printf "| Release branch | Prod release | Platform version | Dev release commit |\n"
    printf "|---|---|---|---|\n"
    local i
    for i in "${!BRANCHES[@]}"; do
        printf "| %s | %s | %s | %s |\n" "${BRANCHES[$i]}" "${PROD_RELEASES[$i]}" "${PLATFORM_VERSIONS[$i]}" "${DEV_COMMITS[$i]}"
    done
    printf "\n"
    if [ "${#WAITING[@]}" -gt 0 ]; then
        printf "These branches are not included yet.\n\n"
        printf -- "- %s\n" "${WAITING[@]}"
        printf "\n"
    fi
    release_pr::job_logs_line
    printf "<!-- %s -->\n\n" "${RELEASE_PR_KEY}"
    printf "/hold\n\nBy submitting this pull request, I confirm that you can use, modify, copy, and redistribute this contribution, under the terms of your choice."
}

function pr_title() {
    echo "Bump prod releases: $(release_pr::join ", " "${BRANCHES[@]}")"
}

cd "${REPO_ROOT}"
release_pr::require_job
release_pr::fetch_main "${MAIN_BRANCH}"
MAIN_REF="upstream/${MAIN_BRANCH}"
AUTOMATED_RELEASE_BRANCHES=$(release_pr::supported_automated_branches "${MAIN_REF}")

if [ "${DRY_RUN}" != "true" ]; then
    release_pr::setup
fi

BRANCHES=()
PROD_RELEASES=()
PLATFORM_VERSIONS=()
DEV_COMMITS=()
CHANGED_FILES=()
WAITING=()

for RELEASE_BRANCH in ${AUTOMATED_RELEASE_BRANCHES}; do
    PROD_RELEASE=$(release_pr::read_file "${MAIN_REF}" "release/${RELEASE_BRANCH}/production/RELEASE")
    DEV_COMMIT=$(release_pr::last_commit "${MAIN_REF}" "release/${RELEASE_BRANCH}/development/RELEASE")
    PROD_COMMIT=$(release_pr::last_commit "${MAIN_REF}" "release/${RELEASE_BRANCH}/production/RELEASE")
    if [ -z "${PROD_RELEASE}" ] || [ -z "${DEV_COMMIT}" ] || [ -z "${PROD_COMMIT}" ]; then
        echo "Skipping ${RELEASE_BRANCH} because it has no development or production RELEASE file"
        continue
    fi

    DEV_PIN=$(release_pr::read_file "${DEV_COMMIT}" "release/${RELEASE_BRANCH}/development/PLATFORM_VERSION")
    if [ -z "${DEV_PIN}" ]; then
        WAITING+=("${RELEASE_BRANCH}: the latest dev release has no development/PLATFORM_VERSION")
        continue
    fi
    if [[ ! "${DEV_PIN}" =~ ^eks\.[0-9]+(-custom\.[0-9]+)?$ ]]; then
        echo "Skipping ${RELEASE_BRANCH} because its dev release platform version ${DEV_PIN} is neither eks.<N> nor eks.<N>-custom.<M>"
        continue
    fi
    PROD_PIN=$(release_pr::read_file "${PROD_COMMIT}" "release/${RELEASE_BRANCH}/production/PLATFORM_VERSION")
    if [ -z "${PROD_PIN}" ]; then
        PROD_DEV_COMMIT=$(release_pr::last_commit "${PROD_COMMIT}" "release/${RELEASE_BRANCH}/development/RELEASE")
        PROD_PIN=$(release_pr::read_file "${PROD_DEV_COMMIT}" "release/${RELEASE_BRANCH}/development/PLATFORM_VERSION")
    fi
    if [ "${DEV_PIN}" == "${PROD_PIN}" ]; then
        if git merge-base --is-ancestor "${DEV_COMMIT}" "${PROD_COMMIT}"; then
            echo "${RELEASE_BRANCH} prod release already follows its latest dev release"
        else
            echo "Skipping ${RELEASE_BRANCH} because prod is already on ${PROD_PIN}. Cut a prod release for this dev release manually."
        fi
        continue
    fi

    BLOCKER=$(prod_blocker "${MAIN_REF}" "${RELEASE_BRANCH}" "${DEV_COMMIT}")
    if [ -n "${BLOCKER}" ]; then
        WAITING+=("${RELEASE_BRANCH}: ${BLOCKER}")
        continue
    fi

    echo "${RELEASE_BRANCH} moves to prod release $(( PROD_RELEASE + 1 )) on ${DEV_PIN}"
    BRANCHES+=("${RELEASE_BRANCH}")
    PROD_RELEASES+=("$(( PROD_RELEASE + 1 ))")
    PLATFORM_VERSIONS+=("${DEV_PIN}")
    DEV_COMMITS+=("${DEV_COMMIT:0:12}")
    CHANGED_FILES+=("release/${RELEASE_BRANCH}/production/RELEASE" "release/${RELEASE_BRANCH}/production/PLATFORM_VERSION")
done

if [ "${#WAITING[@]}" -gt 0 ]; then
    printf "%s\n" "${WAITING[@]}"
fi

if [ "${#BRANCHES[@]}" -eq 0 ]; then
    echo "No release branch is ready for a prod release"
    if [ "${DRY_RUN}" != "true" ]; then
        release_pr::close_stale "${PR_BRANCH}" "This PR is no longer needed because no release branch is ready for a prod release."
    fi
    exit 0
fi

RELEASE_PR_KEY=$(release_key)
TITLE=$(pr_title)
BODY=$(pr_body)

if [ "${DRY_RUN}" == "true" ]; then
    printf "DRY RUN: would push %s with PR \"%s\"\n%s\n" "${PR_BRANCH}" "${TITLE}" "${BODY}"
    exit 0
fi

git checkout --detach "${MAIN_REF}"
for i in "${!BRANCHES[@]}"; do
    echo "${PROD_RELEASES[$i]}" > "release/${BRANCHES[$i]}/production/RELEASE"
    echo "${PLATFORM_VERSIONS[$i]}" > "release/${BRANCHES[$i]}/production/PLATFORM_VERSION"
done
release_pr::publish "${MAIN_BRANCH}" "${PR_BRANCH}" "${TITLE}" "${BODY}" "${CHANGED_FILES[@]}"

echo "===== Ending ${BASH_SOURCE[0]} ====="
