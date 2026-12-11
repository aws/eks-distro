apiVersion: kops.k8s.io/v1alpha2
kind: Cluster
metadata:
  name: {{ .clusterName }}
spec:
  api:
    dns: {}
  {{- if .fileRepository }}
  assets:
    fileRepository: {{ .fileRepository }}
  {{- end }}
  authorization:
    rbac: {}
  channel: stable  
  cloudControllerManager:
    image: {{ .cloud_controller_manager.repository }}:{{ .cloud_controller_manager.tag }}  
  cloudConfig:
    awsEBSCSIDriver:
      enabled: true
  cloudProvider: aws
  configBase: {{ .configBase }}
  containerRuntime: containerd
  containerd:
    sandboxImage: {{ .pause.repository }}:{{ .pause.tag }}
  etcdClusters:
  - cpuRequest: 200m
    etcdMembers:
    - instanceGroup: control-plane-{{.awsRegion}}a
      name: a
    memoryRequest: 100Mi
    name: main
  - cpuRequest: 100m
    etcdMembers:
    - instanceGroup: control-plane-{{.awsRegion}}a
      name: a
    memoryRequest: 100Mi
    name: events
  externalPolicies:
    node:
    - arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
    master:
    - arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
    bastion:
    - arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
  iam:
    allowContainerRegistry: true
    legacy: false
  kubernetesApiAccess:
  - 0.0.0.0/0
  {{if .ipv6}}
  - ::/0
  {{end}}
  kubernetesVersion: {{ .kubernetesVersion }}
  masterPublicName: api.{{ .clusterName }}
  networkCIDR: 172.20.0.0/16
  networking:
    calico: {}
  {{if .ipv6}}
  nonMasqueradeCIDR: ::/0
  {{else}}
    nonMasqueradeCIDR: 100.64.0.0/10
  {{end}}
  sshAccess:
  - 0.0.0.0/0
  {{if .ipv6}}
  - ::/0
  {{end}}
  subnets:
  - cidr: 172.20.32.0/19
    {{if .ipv6}}
    ipv6CIDR: /64#0
    {{end}}
    name: {{.awsRegion}}a
    type: Public
    zone: {{.awsRegion}}a
  - cidr: 172.20.64.0/19
    {{if .ipv6}}
    ipv6CIDR: /64#1
    {{end}}
    name: {{.awsRegion}}b
    type: Public
    zone: {{.awsRegion}}b
  - cidr: 172.20.96.0/19
    {{if .ipv6}}
    ipv6CIDR: /64#2
    {{end}}
    name: {{.awsRegion}}c
    type: Public
    zone: {{.awsRegion}}c
  topology:
    dns:
      type: Public
    masters: public
    nodes: public
  kubeAPIServer:
    image: {{ .kube_apiserver.repository }}:{{ .kube_apiserver.tag }}
    tlsMinVersion: VersionTLS12
    tlsCipherSuites:
    - TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256
    - TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256
    - TLS_ECDHE_ECDSA_WITH_AES_256_GCM_SHA384
    - TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384
    - TLS_ECDHE_ECDSA_WITH_CHACHA20_POLY1305_SHA256
    - TLS_ECDHE_RSA_WITH_CHACHA20_POLY1305_SHA256
  kubeControllerManager:
    image: {{ .kube_controller_manager.repository }}:{{ .kube_controller_manager.tag }}
  kubeScheduler:
    image: {{ .kube_scheduler.repository }}:{{ .kube_scheduler.tag }}
  kubeProxy:
    image: {{ .kube_proxy.repository }}:{{ .kube_proxy.tag }}
  metricsServer:
    enabled: true
    insecure: true
    image: {{ .metrics_server.repository }}:{{ .metrics_server.tag }}
  authentication:
    aws:
      image: {{ .awsiamauth.repository }}:{{ .awsiamauth.tag }}
  kubeDNS:
    provider: CoreDNS
    coreDNSImage: {{ .coredns.repository }}:{{ .coredns.tag }}
  kubelet:
    anonymousAuth: false
    # for 1.19 and above webhook auth is the default mode
    authorizationMode: Webhook
    authenticationTokenWebhook: true
    tlsMinVersion: VersionTLS12
    tlsCipherSuites:
    - TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256
    - TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256
    - TLS_ECDHE_ECDSA_WITH_AES_256_GCM_SHA384
    - TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384
    - TLS_ECDHE_ECDSA_WITH_CHACHA20_POLY1305_SHA256
    - TLS_ECDHE_RSA_WITH_CHACHA20_POLY1305_SHA256

---

apiVersion: kops.k8s.io/v1alpha2
kind: InstanceGroup
metadata:
  labels:
    kops.k8s.io/cluster: {{.clusterName}}
  name: control-plane-{{.awsRegion}}a
spec:
  {{- if .controlPlaneInstanceProfileArn }}
  iam:
    profile: {{ .controlPlaneInstanceProfileArn }}
  {{- end }}
  image: 099720109477/{{ .ubuntuAmi }}
  instanceMetadata:
    httpTokens: required
  machineType: {{ .instanceType }}
  maxSize: 1
  minSize: 1
  nodeLabels:
    kops.k8s.io/instancegroup: control-plane-{{.awsRegion}}a
  role: Master
  subnets:
  - {{.awsRegion}}a
  additionalUserData:
  - name: ssm-install.sh
    type: text/x-shellscript
    content: |
      #!/bin/sh
      sudo snap install amazon-ssm-agent --classic
      sudo snap start amazon-ssm-agent

---

apiVersion: kops.k8s.io/v1alpha2
kind: InstanceGroup
metadata:
  labels:
    kops.k8s.io/cluster: {{.clusterName}}
  name: nodes
spec:
  {{- if .nodeInstanceProfileArn }}
  iam:
    profile: {{ .nodeInstanceProfileArn }}
  {{- end }}
  image: 099720109477/{{ .ubuntuAmi }}
  instanceMetadata:
    httpTokens: required
  machineType: {{ .instanceType }}
  maxSize: 3
  minSize: 3
  nodeLabels:
    kops.k8s.io/instancegroup: nodes
  role: Node
  subnets:
  - {{.awsRegion}}a
  - {{.awsRegion}}b
  - {{.awsRegion}}c
  additionalUserData:
  - name: ssm-install.sh
    type: text/x-shellscript
    content: |
      #!/bin/sh
      sudo snap install amazon-ssm-agent --classic
      sudo snap start amazon-ssm-agent
