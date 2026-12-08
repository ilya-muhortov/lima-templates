# lima-templates

Шаблон VM для разработки на Mac с Apple Silicon. Гостевая система — Ubuntu 24.04 LTS ARM64 с Apple Virtualization Framework (`vz`), 4 vCPU, 8 GiB RAM, диском 50 GiB и часовым поясом `Europe/Warsaw`. Для файловых монтирований выбран VirtioFS, список общих каталогов пуст. Проекты хранятся на диске VM в `~/projects`. Оба режима встроенного containerd отключены.

Для запуска на Mac нужны уже доступные `limactl` (Lima 2.3.0 или новее), Go Task 3.x и системный OpenSSH. Проект устанавливает пакеты только внутри VM.

## Создание и запуск

```bash
task config    # Итоговая конфигурация с учётом настроек Lima
task validate  # Проверка YAML и Bash
task create    # Загрузка образа и создание VM без запуска
task start     # Вывод сохранённой конфигурации и запуск provisioning
task check     # Проверка инструментов через неинтерактивный SSH
```

Имя по умолчанию — `lima-dev`. Чтобы создать несколько VM, передавайте `VM_NAME=<имя>` в каждую команду. Пример — `task create VM_NAME=backend-dev`. `task status` показывает состояние и адрес SSH. `task stop` останавливает VM. `task delete` запрашивает подтверждение на удаление остановленной VM вместе с её виртуальным диском.

Lima объединяет списки `mounts` из шаблона и глобальных настроек. `task validate`, `task create` и `task start` отклоняют итоговую конфигурацию с общими каталогами. Если нужен отдельный набор настроек Lima, укажите другой `LIMA_HOME` во всех командах. [Справочный YAML Lima 2.3.0](https://github.com/lima-vm/lima/blob/v2.3.0/templates/default.yaml) · [Документация VirtioFS](https://lima-vm.io/docs/config/mount/)

## Инструменты в VM

- Системный скрипт устанавливает Python 3.12 с `venv` и заголовочными файлами, Git, curl, wget, tmux, jq, htop, `build-essential`, Docker CLI, Compose и Buildx. Node.js устанавливается из официального архива Linux ARM64 последнего выпуска ветки 24 LTS на момент первого запуска. Скрипт проверяет SHA-256 архива. [Node.js LTS](https://nodejs.org/en/about/previous-releases) · [Репозиторий Docker для Ubuntu](https://docs.docker.com/engine/install/ubuntu/)
- Chromium устанавливается из стабильного канала Snap Store. Из SSH его можно запускать командой `chromium --headless`, а `task check` проверяет доступность `chromium` и выводит его версию. [Chromium для Ubuntu](https://snapcraft.io/install/chromium/ubuntu)
- Пользовательский скрипт устанавливает uv и Go Task. Префикс глобальной установки npm — `~/.local`, поэтому `npm install -g` выполняется без `sudo`. [uv](https://docs.astral.sh/uv/getting-started/installation/) · [Go Task](https://taskfile.dev/docs/installation/)

Lima встраивает оба скрипта в конфигурацию VM при `task create` и выполняет их в порядке `system`, `user` при загрузке. Повторный запуск пропускает готовые установки. Чтобы применить изменённые скрипты к существующей VM, передайте файлы по SSH и выполните сначала `sudo bash provision-system.sh`, затем `bash provision-user.sh` внутри VM. При ошибке первой настройки смотрите `cloud-init status --long` и `sudo tail -n 100 /var/log/cloud-init-output.log` в гостевой системе.

## Docker из macOS

По умолчанию Lima пробрасывает Unix-сокет Docker Desktop `~/.docker/run/docker.sock` с Mac в `~/.lima-docker.sock` внутри VM. `DOCKER_HOST` настраивается для гостевых оболочек при включённом пробросе. `task check` проверяет доступность сервера через этот сокет. Для работы требуется уже запущенная служба Docker на Mac. [Расположение сокета Docker Desktop](https://docs.docker.com/desktop/setup/install/mac-permission-requirements/) · [Проброс сокетов Lima](https://github.com/lima-vm/lima/blob/v2.3.0/templates/default.yaml)

```bash
# VM без проброса Docker
task config DOCKER_FORWARD=0
task create DOCKER_FORWARD=0

# Либо VM с конкретным Unix-сокетом на Mac
task config DOCKER_SOCKET=/absolute/path/docker.sock
task create DOCKER_SOCKET=/absolute/path/docker.sock
```

Параметры `DOCKER_FORWARD` и `DOCKER_SOCKET` применяются при создании VM. Чтобы отключить проброс у существующей VM, остановите её, измените сохранённую конфигурацию и запустите снова.

```bash
task stop
limactl edit --tty=false --set '.portForwards = [] | del(.param.dockerSocket) | .env.LIMA_DEV_DOCKER_FORWARD = "0"' lima-dev
task start
```

Доступ к сокету даёт процессам VM управление хостовой службой Docker. Bind mounts Docker и Compose разрешаются на стороне Docker daemon. Код в `~/projects` внутри Lima можно отправить как контекст сборки, а для данных контейнеров можно использовать именованные volumes. [Bind mounts Docker](https://docs.docker.com/engine/storage/bind-mounts/)

## SSH из Orca и T3 Code

После первого запуска выполните `task ssh-config` и добавьте выведенную строку `Include` в начало `~/.ssh/config` на Mac, перед блоками `Host`. Lima выделяет локальный порт автоматически и записывает параметры подключения, ключ пользователя и сведения для проверки ключа сервера в сгенерированный `ssh.config`. Команда Task только печатает строку для подключения. [SSH в Lima](https://lima-vm.io/docs/usage/ssh/)

```bash
ssh lima-lima-dev
ssh lima-lima-dev 'sh -lc "command -v node npm uv task chromium"'
```

- **Orca** — в **Settings → SSH → Add Target** выберите `lima-lima-dev` через OpenSSH config picker, затем нажмите **Test** и **Save**. Откройте каталог проекта на этом SSH-хосте или выберите его в поле **Run on** при создании worktree. [Документация Orca](https://orca.dev/docs/ssh)
- **T3 Code** — в **Settings → Environments → Add environment → SSH** введите `lima-lima-dev`. Приложение установит свою среду выполнения по SSH. При другом имени VM используйте `lima-<имя>`. [Документация T3 Code](https://t3.codes/docs/remote-access)

Клонируйте рабочий репозиторий в `~/projects` в VM и используйте его гостевой путь в приложениях. Для ручного подключения без `Include` используйте `ssh -F "$(limactl list --format '{{.SSHConfigFile}}' lima-dev)" lima-lima-dev`.
