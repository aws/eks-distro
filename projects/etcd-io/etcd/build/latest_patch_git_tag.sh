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

CLONE_URL="$1"
CURRENT_GIT_TAG="$2"
INTERNAL_GIT_TAG="$3"
MINOR="${CURRENT_GIT_TAG%.*}"
INTERNAL_MINOR="${INTERNAL_GIT_TAG%.*}"

if [ "${MINOR}" = "${INTERNAL_MINOR}" ] || [ "$(printf '%s\n' "${MINOR}" "${INTERNAL_MINOR}" | sort -V | tail -1)" != "${MINOR}" ]; then
  echo "${CURRENT_GIT_TAG}"
  exit 0
fi

LATEST_GIT_TAG="$(git ls-remote --tags --refs "${CLONE_URL}" "refs/tags/${MINOR}.*" \
  | sed 's|.*refs/tags/||' \
  | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' \
  | sort -V | tail -1)"

printf '%s\n' "${CURRENT_GIT_TAG}" "${LATEST_GIT_TAG}" | sort -V | tail -1
