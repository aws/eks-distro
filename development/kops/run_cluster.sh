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

set -eo pipefail
BASEDIR=$(dirname "$0")
echo "This script will create a cluster"
cd "$BASEDIR"
source ./set_environment.sh
$PREFLIGHT_CHECK_PASSED || exit 1
./install_requirements.sh
if [[ -n "${KOPS_FILE_REPOSITORY:-}" && "${ARTIFACT_DOWNLOAD_URL}" == "${KOPS_FILE_REPOSITORY}"/* ]]; then
	source ./serve_docker_tags.sh
	trap 'kill "${DOCKER_TAG_SERVER_PID}" || true' EXIT
fi
./create_values_yaml.sh
./create_configuration.sh
./create_cluster.sh
echo
echo "Run ./cluster_wait.sh"
