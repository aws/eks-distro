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
DRY_RUN="${DRY_RUN:-false}"
SUPPORTED_BRANCHES_FILE="release/SUPPORTED_RELEASE_BRANCHES"

function pr_body() {
    local -r action="$1"
    local -r release_branch="$2"
    local -r end_date="$3"
    if [ "${action}" == "automate" ]; then
        printf "Turns on automated dev, prod, and docs release PRs for %s. EKS extended support for it ends on %s.\n\n" "${release_branch}" "${end_date%%T*}"
        printf "Merge this PR when %s releases no longer need manual setup. Close it to keep %s manual.\n\n" "${release_branch}" "${release_branch}"
    else
        printf "Removes %s from the supported and automated release branches. EKS extended support for it ended on %s, and its last prod release has docs.\n\n" "${release_branch}" "${end_date%%T*}"
        printf "### After merging\n\n"
        printf -- "- [ ] Remove %s from \`releaseBranches\` in \`templater/jobs/utils/utils.go\` in aws/eks-distro-prow-jobs and regenerate the jobs\n\n" "${release_branch}"
    fi
    release_pr::job_logs_line
    printf "<!-- %s -->\n\n" "${RELEASE_PR_KEY}"
    printf "/hold\n\nBy submitting this pull request, I confirm that you can use, modify, copy, and redistribute this contribution, under the terms of your choice."
}

function open_pr() {
    local -r action="$1"
    local -r release_branch="$2"
    local -r end_date="$3"
    local title body
    RELEASE_PR_KEY="release-pr-key: ${action} ${release_branch}"
    if [ "${action}" == "automate" ]; then
        title="Automate releases: ${release_branch}"
    else
        title="Remove ended release branch: ${release_branch}"
    fi
    body=$(pr_body "${action}" "${release_branch}" "${end_date}")

    if [ "${DRY_RUN}" == "true" ]; then
        printf "DRY RUN: would push %s with PR \"%s\"\n%s\n" "${action}-${release_branch}-${MAIN_BRANCH}" "${title}" "${body}"
        return 0
    fi

    git checkout --detach "${MAIN_REF}"
    if [ "${action}" == "automate" ]; then
        echo "${release_branch}" >> "${RELEASE_PR_AUTOMATED_BRANCHES_FILE}"
        sort -V -o "${RELEASE_PR_AUTOMATED_BRANCHES_FILE}" "${RELEASE_PR_AUTOMATED_BRANCHES_FILE}"
    else
        sed -i "/^${release_branch}\$/d" "${SUPPORTED_BRANCHES_FILE}" "${RELEASE_PR_AUTOMATED_BRANCHES_FILE}"
    fi
    release_pr::publish "${MAIN_BRANCH}" "${action}-${release_branch}-${MAIN_BRANCH}" "${title}" "${body}" \
        "${SUPPORTED_BRANCHES_FILE}" "${RELEASE_PR_AUTOMATED_BRANCHES_FILE}"
}

cd "${REPO_ROOT}"
release_pr::require_job
release_pr::fetch_main "${MAIN_BRANCH}"
MAIN_REF="upstream/${MAIN_BRANCH}"

SUPPORTED_BRANCHES=$(git show "${MAIN_REF}:${SUPPORTED_BRANCHES_FILE}")
AUTOMATED_BRANCHES=$(release_pr::automated_branches "${MAIN_REF}")
CLUSTER_VERSIONS=$(release_pr::cluster_versions)

if [ "${DRY_RUN}" != "true" ]; then
    release_pr::setup
fi

for RELEASE_BRANCH in ${SUPPORTED_BRANCHES}; do
    END_DATE=$(release_pr::support_end_date "${CLUSTER_VERSIONS}" "${RELEASE_BRANCH}")
    if [ -z "${END_DATE}" ]; then
        echo "Skipping ${RELEASE_BRANCH} because EKS returned no end of extended support date"
        continue
    fi

    ENDED=$(release_pr::has_ended "${END_DATE}")
    if [ "${ENDED}" == "yes" ]; then
        ACTION="remove"
        if [ "${DRY_RUN}" != "true" ]; then
            release_pr::close_stale "automate-${RELEASE_BRANCH}-${MAIN_BRANCH}" "This PR is no longer needed because EKS extended support for ${RELEASE_BRANCH} has ended."
        fi
    elif grep -qxF "${RELEASE_BRANCH}" <<< "${AUTOMATED_BRANCHES}"; then
        echo "${RELEASE_BRANCH} is automated and supported until ${END_DATE}"
        continue
    else
        ACTION="automate"
    fi

    PROD_RELEASE=$(release_pr::read_file "${MAIN_REF}" "release/${RELEASE_BRANCH}/production/RELEASE")
    if ! git cat-file -e "${MAIN_REF}:docs/contents/releases/${RELEASE_BRANCH}/${PROD_RELEASE:-0}" 2>/dev/null; then
        echo "Waiting to ${ACTION} ${RELEASE_BRANCH} until prod release ${PROD_RELEASE:-0} has docs"
        continue
    fi
    open_pr "${ACTION}" "${RELEASE_BRANCH}" "${END_DATE}"
done

echo "===== Ending ${BASH_SOURCE[0]} ====="
