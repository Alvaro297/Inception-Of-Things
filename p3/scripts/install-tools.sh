#!/usr/bin/env bash
set -euo pipefail

if ! command -v apt-get >/dev/null || ! command -v dpkg >/dev/null; then
  printf 'Ejecuta este script en Debian o Ubuntu.\n' >&2
  exit 1
fi

# Las imágenes v1 y v2 del enunciado se ejecutan en Linux amd64.
if [[ $(dpkg --print-architecture) != amd64 ]]; then
  echo "Usa una VM Debian o Ubuntu amd64 para ejecutar wil42/playground." >&2
  exit 1
fi

k3d_version=v5.9.0
kubectl_version=v1.34.13
k3d_sha=06d8f25bc3a971c4eb29e0ff08429b180402db0f4dec838c9eac427e296800a0
kubectl_sha=b4bb494e9466a7a94bb851414548bc0d3e2f8da90757e6eccc3371e648648591

as_root=()
if (( EUID != 0 )); then
  as_root=(sudo)
fi

packages=(ca-certificates curl git)
if ! command -v docker >/dev/null; then
  packages+=(docker.io)
fi
"${as_root[@]}" apt-get update
"${as_root[@]}" apt-get install -y "${packages[@]}"

download=$(mktemp)
trap 'rm -f -- "$download"' EXIT

# Comprueba el archivo antes de instalarlo con privilegios de administrador.
install_binary() {
  local name=$1 url=$2 sha=$3
  curl -fsSL --retry 3 "$url" -o "$download"
  printf '%s  %s\n' "$sha" "$download" | sha256sum --check --strict
  "${as_root[@]}" install -m 0755 "$download" "/usr/local/bin/$name"
}

if ! command -v k3d >/dev/null; then
  install_binary k3d "https://github.com/k3d-io/k3d/releases/download/$k3d_version/k3d-linux-amd64" "$k3d_sha"
fi
if ! command -v kubectl >/dev/null; then
  install_binary kubectl "https://dl.k8s.io/release/$kubectl_version/bin/linux/amd64/kubectl" "$kubectl_sha"
fi

if ! docker info >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
  "${as_root[@]}" systemctl start docker
fi
if ! docker info >/dev/null 2>&1; then
  if (( EUID != 0 )) && getent group docker >/dev/null && sudo docker info >/dev/null 2>&1; then
    sudo usermod -aG docker "$(id -un)"
    printf 'Cierra la sesión y vuelve a entrar para activar el grupo docker.\n' >&2
  else
    printf 'Comprueba que el motor Docker está iniciado y que tienes acceso a él.\n' >&2
  fi
  exit 1
fi

docker --version
k3d version
kubectl version --client
