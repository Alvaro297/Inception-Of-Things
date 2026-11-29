#!/usr/bin/env bash
set -euo pipefail

conf_dir=$(cd -- "$(dirname -- "$0")/../confs" && pwd)
cluster=iot-p3
argo_manifest=https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.2/manifests/install.yaml

if (( $# != 0 )); then
  echo "Configura repoURL en p3/confs/application.yaml y ejecuta este script sin argumentos." >&2
  exit 1
fi

# Todos los comandos de Kubernetes se dirigen al clúster de P3.
kube() {
  kubectl --context "k3d-$cluster" "$@"
}

# El puerto 8888 de la VM llega al NodePort 30888 del Service de Playground.
if k3d cluster list "$cluster" >/dev/null 2>&1; then
  k3d cluster start "$cluster" --timeout 120s
  k3d kubeconfig merge "$cluster" --kubeconfig-merge-default --kubeconfig-switch-context=false >/dev/null
else
  k3d cluster create "$cluster" --image rancher/k3s:v1.34.13-k3s1 \
    --port "127.0.0.1:8888:30888@server:0" --kubeconfig-switch-context=false --timeout 120s
fi

# Argo CD vive en argocd. Los Pods de Playground se ejecutan en dev.
for namespace in argocd dev; do
  kube create namespace "$namespace" --dry-run=client -o yaml | kube apply -f -
done

kube apply -n argocd --server-side --force-conflicts -f "$argo_manifest"
kube wait --for=condition=Established crd/applications.argoproj.io --timeout=120s

# Solo registramos la Application. Argo CD lee el Deployment y el Service de GitHub.
kube apply -f "$conf_dir/application.yaml"
repo_url=$(kube -n argocd get application playground -o jsonpath='{.spec.source.repoURL}')
echo "Esperando a que Argo CD despliegue Playground desde $repo_url ..."
for condition in "{.status.sync.comparedTo.source.repoURL}=$repo_url" \
                 '{.status.sync.status}=Synced' '{.status.health.status}=Healthy'; do
  if ! kube -n argocd wait application/playground --for="jsonpath=$condition" --timeout=6m; then
    kube -n argocd describe application playground >&2
    exit 1
  fi
done

curl --fail --silent --show-error --retry 5 --retry-connrefused --max-time 5 http://127.0.0.1:8888/
