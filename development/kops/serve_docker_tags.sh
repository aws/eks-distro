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

KUBERNETES_PATH="${ARTIFACT_DOWNLOAD_URL#s3://*/}/kubernetes/${KUBERNETES_VERSION}"
DOCKER_TAG_DIR=$(mktemp -d)
for component in kube-apiserver kube-controller-manager kube-scheduler kube-proxy; do
	aws s3 cp --quiet "${ARTIFACT_DOWNLOAD_URL}/kubernetes/${KUBERNETES_VERSION}/bin/linux/amd64/${component}.docker_tag" "${DOCKER_TAG_DIR}/${KUBERNETES_PATH}/bin/linux/amd64/${component}.docker_tag"
done
DOCKER_TAG_PORT=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
python3 -m http.server "${DOCKER_TAG_PORT}" --bind 127.0.0.1 --directory "${DOCKER_TAG_DIR}" > /dev/null 2>&1 &
DOCKER_TAG_SERVER_PID=$!
export KOPS_KUBERNETES_URL="http://127.0.0.1:${DOCKER_TAG_PORT}/${KUBERNETES_PATH}"
for _ in $(seq 1 30); do
	curl -sf "${KOPS_KUBERNETES_URL}/bin/linux/amd64/kube-apiserver.docker_tag" > /dev/null && break
	sleep 1
done
curl -sf "${KOPS_KUBERNETES_URL}/bin/linux/amd64/kube-apiserver.docker_tag" > /dev/null
