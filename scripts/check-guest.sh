#!/bin/bash
set -euo pipefail

trap 'printf "Проверка VM завершилась ошибкой на строке %s (%s).\n" "$LINENO" "$BASH_COMMAND" >&2' ERR
timeout 20m cloud-init status --wait
source /etc/os-release
[[ $ID == ubuntu && $VERSION_ID == 24.04 && $(uname -m) == aarch64 ]]
[[ $(nproc) == 4 && $(timedatectl show -p Timezone --value) == Europe/Warsaw ]]
printf '%s (%s), %s CPU, %s\n' "$PRETTY_NAME" "$(uname -m)" "$(nproc)" "$(timedatectl show -p Timezone --value)"

python_version=$(python3.12 --version)
[[ $python_version == 'Python 3.12.'* ]]
printf '%s\n' "$python_version"
node -e 'const [major, minor] = process.versions.node.split(".").map(Number); process.exit(major === 24 && minor >= 10 ? 0 : 1)'
[[ $(npm config get prefix) == "$HOME/.local" && -w $(npm config get prefix) ]]
sh -lc 'command -v node npm uv task chromium'
for executable in node npm uv uvx task git curl wget tmux jq htop make gcc g++ docker chromium; do
  "$executable" --version
done
docker compose version
docker buildx version

if [[ $1 == 1 ]]; then
  [[ -S $HOME/.lima-docker.sock && ${DOCKER_HOST:-} == "unix://$HOME/.lima-docker.sock" ]]
  timeout 15s docker version --format 'Docker Server {{.Server.Version}}'
else
  [[ ${DOCKER_HOST:-} != "unix://$HOME/.lima-docker.sock" ]]
  printf 'Проброс Docker socket отключён.\n'
fi
