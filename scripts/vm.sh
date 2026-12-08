#!/bin/bash
set -euo pipefail

name=${VM_NAME:-lima-dev}
if [[ ! $name =~ ^[a-z0-9][a-z0-9-]*$ ]]; then
  printf 'VM_NAME должен начинаться с буквы a–z или цифры и содержать только a–z, 0–9 и дефисы.\n' >&2
  exit 1
fi

project_dir=$(cd -- "$(dirname -- "$0")/.." && pwd)
template=$project_dir/lima.yaml
instance_dir=${LIMA_HOME:-$HOME/.lima}/$name
instance_config=$instance_dir/lima.yaml

prepare_template() {
  local -a options=()
  case ${DOCKER_FORWARD:-1} in
    0) options+=(--set '.portForwards = [] | del(.param.dockerSocket) | .env.LIMA_DEV_DOCKER_FORWARD = "0"') ;;
    1)
      if [[ -n ${DOCKER_SOCKET:-} ]]; then
        if [[ $DOCKER_SOCKET != /* || $DOCKER_SOCKET == *:* ]]; then
          printf 'DOCKER_SOCKET должен быть абсолютным путём к Unix-сокету без двоеточий.\n' >&2
          exit 1
        fi
        options+=(--param "dockerSocket=$DOCKER_SOCKET")
      fi
      ;;
    *) printf 'DOCKER_FORWARD принимает 0 или 1.\n' >&2; exit 1 ;;
  esac

  scratch=$(mktemp -d "${TMPDIR:-/tmp}/lima-templates.XXXXXX")
  trap 'rm -rf -- "$scratch"' EXIT
  template_to_create=$scratch/$name.yaml
  limactl template copy --embed-all ${options[@]+"${options[@]}"} "$template" "$template_to_create"
}

require_instance() {
  if [[ ! -f $instance_config ]]; then
    printf 'VM %s ещё не создана. Выполните task create.\n' "$name" >&2
    exit 1
  fi
}

validate_config() {
  local mounts
  limactl validate --fill "$1" >/dev/null
  mounts=$(limactl template yq "$1" '.mounts | length')
  if [[ $mounts != 0 ]]; then
    printf 'Итоговая конфигурация содержит общие каталоги. Проверьте mounts в _config/default.yaml и _config/override.yaml каталога LIMA_HOME.\n' >&2
    exit 1
  fi
}

show_config() {
  limactl template yq "$1" '
    pick(["minimumLimaVersion", "vmType", "arch", "images", "cpus", "memory", "disk", "timezone", "mountType", "ssh"])
    + {"mounts": (.mounts // []),
       "containerd": (.containerd | pick(["system", "user"])),
       "portForwards": [.portForwards[] | pick(["hostSocket", "guestSocket", "reverse"])],
       "provision": [.provision[].mode]}'
}

case ${1:-} in
  config|validate|create)
    if [[ $1 == create && -f $instance_config ]]; then
      printf 'VM %s уже создана. Используется сохранённая конфигурация.\n' "$name"
      exit 0
    fi
    prepare_template
    validate_config "$template_to_create"
    case $1 in
      config) show_config "$template_to_create" ;;
      create) limactl create --tty=false --name="$name" "$template_to_create" ;;
    esac
    ;;
  start)
    require_instance
    validate_config "$instance_config"
    show_config "$instance_config"
    host_socket=$(limactl template yq "$instance_config" '.portForwards[] | select(.reverse == true and (.guestSocket | test("/\\.lima-docker\\.sock$"))) | .hostSocket')
    if [[ -n $host_socket && ! -S $host_socket ]]; then
      printf 'Сокет %s пока недоступен. Для Docker внутри VM запустите службу Docker на Mac.\n' "$host_socket" >&2
    fi
    limactl start --tty=false --progress --timeout=20m "$name"
    ;;
  stop)
    if [[ -f $instance_config ]]; then
      status=$(limactl list --format '{{.Status}}' "$name")
      if [[ $status != Stopped ]]; then
        limactl stop "$name"
      fi
    fi
    ;;
  delete)
    if [[ -f $instance_config ]]; then
      limactl delete "$name"
    fi
    ;;
  status) limactl list "$name" ;;
  ssh-config)
    require_instance
    if [[ ! -f $instance_dir/ssh.config ]]; then
      printf 'Lima запишет ssh.config при первом запуске VM.\n' >&2
      exit 1
    fi
    printf 'Include "%s"\n' "$instance_dir/ssh.config"
    ;;
  check)
    require_instance
    validate_config "$instance_config"
    docker_forward=$(limactl template yq "$instance_config" '.env.LIMA_DEV_DOCKER_FORWARD // "0"')
    if [[ $docker_forward != 0 && $docker_forward != 1 ]]; then
      printf 'Неверное значение LIMA_DEV_DOCKER_FORWARD.\n' >&2
      exit 1
    fi
    ssh -T -o BatchMode=yes -o ConnectTimeout=10 -F "$instance_dir/ssh.config" "lima-$name" \
      "bash -s -- $docker_forward" < "$project_dir/scripts/check-guest.sh"
    ;;
  *) printf 'Использование: %s {config|validate|create|start|stop|delete|status|ssh-config|check}\n' "$0" >&2; exit 2 ;;
esac
