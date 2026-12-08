#!/bin/bash
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  printf 'Запустите системный provisioning от root внутри Ubuntu VM.\n' >&2
  exit 1
fi

source /etc/os-release
if [[ $ID != ubuntu || $VERSION_CODENAME != noble || $(dpkg --print-architecture) != arm64 ]]; then
  printf 'Требуется Ubuntu 24.04 ARM64.\n' >&2
  exit 1
fi

exec 9>/run/lock/lima-dev-system.lock
flock 9
export DEBIAN_FRONTEND=noninteractive
apt_options=(-o DPkg::Lock::Timeout=180 -o Acquire::Retries=3)
curl_options=(--fail --silent --show-error --location --retry 3)
work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT

apt_install_missing() {
  local package
  local -a missing=()
  for package in "$@"; do
    if [[ $(dpkg-query -W -f='${db:Status-Status}' "$package" 2>/dev/null) != installed ]]; then
      missing+=("$package")
    fi
  done
  if (( ${#missing[@]} )); then
    apt-get "${apt_options[@]}" update
    apt-get "${apt_options[@]}" install -y --no-install-recommends "${missing[@]}"
  fi
}

apt_install_missing ca-certificates curl wget git tmux jq htop build-essential \
  python3.12 python3.12-dev python3.12-venv xz-utils snapd

install -d -m 0755 /etc/apt/keyrings
if [[ ! -s /etc/apt/keyrings/docker.asc ]]; then
  curl "${curl_options[@]}" https://download.docker.com/linux/ubuntu/gpg -o "$work_dir/docker.asc"
  install -m 0644 "$work_dir/docker.asc" /etc/apt/keyrings/docker.asc
fi
cat > "$work_dir/lima-dev-docker.sources" <<'EOF'
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: noble
Components: stable
Architectures: arm64
Signed-By: /etc/apt/keyrings/docker.asc
EOF
docker_source=/etc/apt/sources.list.d/lima-dev-docker.sources
if ! cmp -s "$work_dir/lima-dev-docker.sources" "$docker_source"; then
  install -m 0644 "$work_dir/lima-dev-docker.sources" "$docker_source"
fi
apt_install_missing docker-ce-cli docker-compose-plugin docker-buildx-plugin

node_root=/opt/lima-dev
node_bin=$node_root/node/bin
if ! "$node_bin/node" -e 'const [major, minor] = process.versions.node.split(".").map(Number); process.exit(major === 24 && minor >= 10 ? 0 : 1)' 2>/dev/null \
    || [[ ! -x $node_bin/npm || ! -x $node_bin/npx ]]; then
  node_dist=https://nodejs.org/dist
  curl "${curl_options[@]}" "$node_dist/latest-v24.x/SHASUMS256.txt" -o "$work_dir/SHASUMS256.txt"
  checksum=$(awk '$2 ~ /^node-v24\.[0-9]+\.[0-9]+-linux-arm64\.tar\.xz$/ {print; exit}' "$work_dir/SHASUMS256.txt")
  if [[ ! $checksum =~ ^([[:xdigit:]]{64})[[:space:]]+(node-(v24\.[0-9]+\.[0-9]+)-linux-arm64\.tar\.xz)$ ]]; then
    printf 'В индексе Node.js 24 отсутствует контрольная сумма архива Linux ARM64.\n' >&2
    exit 1
  fi
  archive=${BASH_REMATCH[2]}
  version=${BASH_REMATCH[3]}
  release=${archive%.tar.xz}

  install -d -m 0755 "$node_root"
  stage_dir=$(mktemp -d "$node_root/.node.XXXXXX")
  trap 'rm -rf -- "$work_dir" "$stage_dir"' EXIT
  curl "${curl_options[@]}" "$node_dist/$version/$archive" -o "$work_dir/$archive"
  (cd "$work_dir" && printf '%s\n' "$checksum" | sha256sum --check --strict)
  tar --extract --xz --file "$work_dir/$archive" --directory "$stage_dir" --no-same-owner
  rm -rf -- "$node_root/$release"
  mv -T -- "$stage_dir/$release" "$node_root/$release"
  ln -sfnT -- "$release" "$node_root/node"
fi

for executable in node npm npx; do
  target=/usr/local/bin/$executable
  if [[ $(readlink "$target" 2>/dev/null) != "$node_bin/$executable" ]]; then
    ln -sfnT -- "$node_bin/$executable" "$target"
  fi
done

if ! snap list chromium >/dev/null 2>&1; then
  systemctl start snapd.socket
  timeout 180s snap wait system seed.loaded
  snap install chromium --channel=latest/stable
fi
