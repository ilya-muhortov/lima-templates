#!/bin/bash
set -euo pipefail

if [[ $EUID -eq 0 ]]; then
  printf 'Запустите пользовательский provisioning от пользователя VM.\n' >&2
  exit 1
fi

mkdir -p "$HOME/.local/bin" "$HOME/.local/state" "$HOME/.config/lima-dev" "$HOME/projects"
exec 9>"$HOME/.local/state/lima-dev-provision.lock"
flock 9

work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT
curl_options=(--fail --silent --show-error --location --retry 3)

shell_env=$HOME/.config/lima-dev/environment.sh
cat > "$work_dir/environment.sh" <<'EOF'
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) export PATH="$HOME/.local/bin:$PATH" ;;
esac
case ":$PATH:" in
  *:/snap/bin:*) ;;
  *) export PATH="$PATH:/snap/bin" ;;
esac
if [ "${LIMA_DEV_DOCKER_FORWARD:-0}" = 1 ] && [ -z "${DOCKER_HOST:-}" ] && [ -z "${DOCKER_CONTEXT:-}" ]; then
  export DOCKER_HOST="unix://$HOME/.lima-docker.sock"
fi
EOF
if ! cmp -s "$work_dir/environment.sh" "$shell_env"; then
  install -m 0644 "$work_dir/environment.sh" "$shell_env"
fi

# Ubuntu's .bashrc returns early over non-interactive SSH. Login shells
# invoked as sh read .profile instead.
source_line='. "$HOME/.config/lima-dev/environment.sh"'
for shell_rc in "$HOME/.bashrc" "$HOME/.profile"; do
  if ! grep -Fxq "$source_line" "$shell_rc" 2>/dev/null; then
    shell_rc_tmp=$(mktemp "$HOME/.lima-dev-profile.XXXXXX")
    trap 'rm -rf -- "$work_dir"; rm -f -- "$shell_rc_tmp"' EXIT
    printf '%s\n\n' "$source_line" > "$shell_rc_tmp"
    if [[ -f $shell_rc ]]; then
      cat "$shell_rc" >> "$shell_rc_tmp"
      chmod --reference="$shell_rc" "$shell_rc_tmp"
    fi
    mv -T -- "$shell_rc_tmp" "$shell_rc"
  fi
done
source "$shell_env"

if [[ $(npm config get prefix) != "$HOME/.local" ]]; then
  npm config set prefix "$HOME/.local" --location=user
fi

if ! "$HOME/.local/bin/uv" --version >/dev/null 2>&1 || [[ ! -x $HOME/.local/bin/uvx ]]; then
  curl "${curl_options[@]}" https://astral.sh/uv/install.sh -o "$work_dir/uv-install.sh"
  UV_INSTALL_DIR="$HOME/.local/bin" UV_NO_MODIFY_PATH=1 sh "$work_dir/uv-install.sh"
fi
if ! "$HOME/.local/bin/task" --version >/dev/null 2>&1; then
  curl "${curl_options[@]}" https://taskfile.dev/install.sh -o "$work_dir/task-install.sh"
  sh "$work_dir/task-install.sh" -b "$HOME/.local/bin"
fi

uv --version
task --version
