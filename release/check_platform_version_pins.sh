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

RELEASE_BRANCH="${1?First required argument is release branch for example 1-36}"

ROOT_DIR="$(git rev-parse --show-toplevel)"
PROD_PIN_FILE="release/${RELEASE_BRANCH}/production/PLATFORM_VERSION"
DEV_PIN_FILE="release/${RELEASE_BRANCH}/development/PLATFORM_VERSION"
OVERRIDE_FILE="release/${RELEASE_BRANCH}/production/ALLOW_PLATFORM_VERSION_MISMATCH"

function read_pin() {
    local -r pin_file="${ROOT_DIR}/$1"
    if [ -f "${pin_file}" ]; then
        tr -d '[:space:]' < "${pin_file}"
    fi
}

PROD_PIN="$(read_pin "${PROD_PIN_FILE}")"
DEV_PIN="$(read_pin "${DEV_PIN_FILE}")"

if [ "${PROD_PIN}" == "${DEV_PIN}" ]; then
    echo "${PROD_PIN_FILE} and ${DEV_PIN_FILE} both pin '${PROD_PIN}'"
    exit 0
fi

if [ -f "${ROOT_DIR}/${OVERRIDE_FILE}" ] || [ "${ALLOW_PLATFORM_VERSION_MISMATCH:-false}" == "true" ]; then
    echo "WARNING: ${PROD_PIN_FILE} pins '${PROD_PIN}' and ${DEV_PIN_FILE} pins '${DEV_PIN}'. Publishing anyway because of ${OVERRIDE_FILE} or ALLOW_PLATFORM_VERSION_MISMATCH=true."
    exit 0
fi

echo "ERROR: ${PROD_PIN_FILE} pins '${PROD_PIN}' and ${DEV_PIN_FILE} pins '${DEV_PIN}'. The prod release must publish the platform version the dev release tested." >&2
echo "To publish anyway, add ${OVERRIDE_FILE} in the prod release PR, or set ALLOW_PLATFORM_VERSION_MISMATCH=true for a manual run." >&2
exit 1
