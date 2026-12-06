#!/usr/bin/env bash
# One-shot installer for the Go/DevOps tools used by this Neovim config.
#
#   sudo bash docs/install-go-devops-tools.sh
#
# Without root, it installs into ~/.local instead (make sure ~/.local/bin is in PATH).
# Re-running is safe: existing binaries are kept unless UPGRADE=1.
set -euo pipefail

PREFIX="${PREFIX:-/usr/local}"
UPGRADE="${UPGRADE:-0}"
OS="$(uname -s)"
ARCH="$(uname -m)"

if [[ "$OS" != "Linux" ]]; then
  echo "This script supports Linux. On macOS use Homebrew (see docs/go-devops.md)." >&2
  exit 1
fi

case "$ARCH" in
  x86_64 | amd64) ARCH=amd64 ;;
  aarch64 | arm64) ARCH=arm64 ;;
  *) echo "Unsupported architecture: $ARCH" >&2; exit 1 ;;
esac

if [[ ! -w "$PREFIX" ]]; then
  PREFIX="${HOME}/.local"
  echo "No write access to /usr/local, using ${PREFIX}" >&2
fi

BIN="${PREFIX}/bin"
mkdir -p "$BIN"
export PATH="${BIN}:${PATH}"

log() { printf '\n==> %s\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }
tmp() { mktemp -d; }

apt_install() {
  if have apt-get; then
    DEBIAN_FRONTEND=noninteractive apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$@"
  else
    echo "Missing dependencies: $*" >&2
    exit 1
  fi
}

for dep in curl tar unzip jq; do
  have "$dep" || apt_install "$dep"
done
have xz || apt_install xz-utils

install_go() {
  if have go && go version 2>/dev/null | grep -qE '^go version go[0-9]'; then
    return
  fi

  local version file work
  version="$(curl -fsSL https://go.dev/dl/?mode=json | jq -r '[.[] | select(.stable)][0].version')"
  file="$(curl -fsSL https://go.dev/dl/?mode=json |
    jq -r --arg v "$version" --arg arch "$ARCH" '.[] | select(.version == $v) | .files[]
      | select(.os == "linux" and .arch == $arch and .kind == "archive") | .filename' |
    head -1)"
  [[ -n "$file" ]]

  work="$(tmp)"
  log "Installing Go ${version}"
  curl -fsSL -o "${work}/go.tar.gz" "https://go.dev/dl/${file}"
  rm -rf "${PREFIX}/go"
  tar -C "$PREFIX" -xzf "${work}/go.tar.gz"
  ln -sf "${PREFIX}/go/bin/go" "${BIN}/go"
  ln -sf "${PREFIX}/go/bin/gofmt" "${BIN}/gofmt"
  rm -rf "$work"
}

npm_install_globals() {
  log "Installing Node-based language servers"
  NPM_CONFIG_PREFIX="$PREFIX" npm install -g \
    yaml-language-server \
    vscode-langservers-extracted \
    dockerfile-language-server-nodejs \
    @ansible/ansible-language-server \
    @microsoft/compose-language-service \
    bash-language-server \
    pyright \
    tree-sitter-cli
}

install_node() {
  local major=""
  if have node; then
    major="$(node -v | sed 's/^v//' | cut -d. -f1)"
  fi
  if [[ -n "$major" && "$major" -ge 20 ]]; then
    return
  fi

  local version work dir
  version="$(curl -fsSL https://nodejs.org/dist/index.json |
    jq -r '[.[] | select(.lts != false)][0].version')"
  dir="node-${version}-linux-x64"
  work="$(tmp)"
  log "Installing Node ${version}"
  curl -fsSL -o "${work}/node.tar.xz" "https://nodejs.org/dist/${version}/${dir}.tar.xz"
  mkdir -p "${PREFIX}/lib/nodejs"
  tar -C "${PREFIX}/lib/nodejs" -xJf "${work}/node.tar.xz"
  for bin in node npm npx corepack; do
    [[ -e "${PREFIX}/lib/nodejs/${dir}/bin/${bin}" ]] &&
      ln -sf "${PREFIX}/lib/nodejs/${dir}/bin/${bin}" "${BIN}/${bin}"
  done
  rm -rf "$work"
}

install_bin() {
  local name="$1" url="$2"
  if have "$name" && [[ "$UPGRADE" != "1" ]]; then
    return
  fi
  local work
  work="$(tmp)"
  log "Installing ${name}"
  curl -fsSL -o "${work}/${name}" "$url"
  install -m 0755 "${work}/${name}" "${BIN}/${name}"
  rm -rf "$work"
}

install_zip_bin() {
  local name="$1" url="$2" member="$3"
  if have "$name" && [[ "$UPGRADE" != "1" ]]; then
    return
  fi
  local work
  work="$(tmp)"
  log "Installing ${name}"
  curl -fsSL -o "${work}/archive.zip" "$url"
  unzip -q -o "${work}/archive.zip" -d "$work"
  install -m 0755 "${work}/${member}" "${BIN}/${name}"
  rm -rf "$work"
}

install_go_tools() {
  local missing=0 exe
  for exe in gopls goimports gofumpt shfmt dlv golangci-lint golangci-lint-langserver sqls; do
    have "$exe" || missing=1
  done
  have helm_ls || have helm-ls || missing=1
  if [[ "$UPGRADE" != "1" && "$missing" == "0" ]]; then
    return
  fi

  log "Installing Go tools (gopls, goimports, gofumpt, shfmt, dlv, golangci-lint, sqls, helm-ls)"
  export GOBIN="$BIN"
  export GOFLAGS=-mod=mod
  go install golang.org/x/tools/gopls@latest
  go install golang.org/x/tools/cmd/goimports@latest
  go install mvdan.cc/gofumpt@latest
  go install mvdan.cc/sh/v3/cmd/shfmt@latest
  go install github.com/go-delve/delve/cmd/dlv@latest
  # golangci-lint explicitly recommends its binary installer over `go install`.
  curl -sSfL https://golangci-lint.run/install.sh | sh -s -- -b "$BIN"
  go install github.com/nametake/golangci-lint-langserver@latest
  go install github.com/sqls-server/sqls@latest
  go install github.com/mrjosh/helm-ls@latest

  # helm-ls may build as helm-ls while the LSP config expects helm_ls.
  if [[ -x "${BIN}/helm-ls" && ! -e "${BIN}/helm_ls" ]]; then
    ln -sf "${BIN}/helm-ls" "${BIN}/helm_ls"
  fi
}

install_lua_ls() {
  [[ "$UPGRADE" == "1" ]] || ! have lua-language-server || return

  local version arch dir work
  version="$(curl -fsSL https://api.github.com/repos/LuaLS/lua-language-server/releases/latest | jq -r .tag_name)"
  case "$ARCH" in
    amd64) arch=x64 ;;
    arm64) arch=arm64 ;;
  esac
  dir="${PREFIX}/lib/lua-language-server"
  work="$(tmp)"

  log "Installing lua-language-server ${version}"
  curl -fsSL -o "${work}/lua-ls.tar.gz" \
    "https://github.com/LuaLS/lua-language-server/releases/download/${version}/lua-language-server-${version}-linux-${arch}.tar.gz"
  rm -rf "$dir"
  mkdir -p "$dir"
  tar -C "$dir" -xzf "${work}/lua-ls.tar.gz"
  ln -sfn "${dir}/bin/lua-language-server" "${BIN}/lua-language-server"
  rm -rf "$work"
}

install_terraform() {
  [[ "$UPGRADE" == "1" ]] || ! have terraform || return
  local version url
  version="$(curl -fsSL https://checkpoint-api.hashicorp.com/v1/check/terraform | jq -r .current_version)"
  url="https://releases.hashicorp.com/terraform/${version}/terraform_${version}_linux_${ARCH}.zip"
  install_zip_bin terraform "$url" terraform
}

install_terraform_ls() {
  [[ "$UPGRADE" == "1" ]] || ! have terraform-ls || return
  local version url
  version="$(curl -fsSL https://releases.hashicorp.com/terraform-ls/index.json |
    jq -r '.versions | keys[]' | sort -V | tail -1)"
  url="https://releases.hashicorp.com/terraform-ls/${version}/terraform-ls_${version}_linux_${ARCH}.zip"
  install_zip_bin terraform-ls "$url" terraform-ls
}

install_helm() {
  [[ "$UPGRADE" == "1" ]] || ! have helm || return

  # Official Helm installer, used when it can write to /usr/local.
  if [[ "$PREFIX" == "/usr/local" ]]; then
    log "Installing helm with the official installer"
    local script
    script="$(tmp)/get-helm.sh"
    curl -fsSL -o "$script" https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-4
    bash "$script"
    return
  fi

  local version work
  version="$(curl -fsSL https://api.github.com/repos/helm/helm/releases/latest | jq -r .tag_name)"
  work="$(tmp)"
  log "Installing helm ${version}"
  curl -fsSL -o "${work}/helm.tar.gz" "https://get.helm.sh/helm-${version}-linux-${ARCH}.tar.gz"
  tar -C "$work" -xzf "${work}/helm.tar.gz"
  install -m 0755 "${work}/linux-${ARCH}/helm" "${BIN}/helm"
  rm -rf "$work"
}

install_kubectl() {
  [[ "$UPGRADE" == "1" ]] || ! have kubectl || return
  local version
  version="$(curl -fsSL https://dl.k8s.io/release/stable.txt)"
  install_bin kubectl "https://dl.k8s.io/release/${version}/bin/linux/${ARCH}/kubectl"
}

install_docker_compose() {
  have docker || return
  docker compose version >/dev/null 2>&1 && return

  local version work dir
  version="$(curl -fsSL https://api.github.com/repos/docker/compose/releases/latest | jq -r .tag_name)"
  work="$(tmp)"
  log "Installing docker compose ${version}"
  curl -fsSL -o "${work}/docker-compose" \
    "https://github.com/docker/compose/releases/download/${version}/docker-compose-linux-x86_64"
  if [[ "$PREFIX" == "/usr/local" ]]; then
    dir="${PREFIX}/lib/docker/cli-plugins"
  else
    dir="${HOME}/.docker/cli-plugins"
  fi
  mkdir -p "$dir"
  install -m 0755 "${work}/docker-compose" "${dir}/docker-compose"
  ln -sf "${dir}/docker-compose" "${BIN}/docker-compose"
  rm -rf "$work"
}

install_ansible() {
  if ! have pipx; then
    apt_install pipx
  fi

  # Ansible documents pipx as the preferred installation method.
  local -a flags=()
  if [[ "$PREFIX" == "/usr/local" && "$(id -u)" == "0" ]]; then
    flags+=(--global)
  fi

  log "Installing ansible + ansible-lint with pipx"
  pipx install "${flags[@]}" --include-deps ansible || pipx upgrade "${flags[@]}" ansible
  pipx install "${flags[@]}" ansible-lint || pipx upgrade "${flags[@]}" ansible-lint

  # Make the pipx apps visible even in non-login shells.
  local pipx_bin="${HOME}/.local/bin"
  for bin in ansible ansible-playbook ansible-galaxy ansible-lint ansible-config; do
    if [[ -x "${pipx_bin}/${bin}" && ! -e "${BIN}/${bin}" ]]; then
      ln -sf "${pipx_bin}/${bin}" "${BIN}/${bin}"
    fi
  done
}

install_go
install_node

log "Installing DevOps CLIs"
install_terraform
install_terraform_ls
install_helm
install_kubectl
install_docker_compose

install_go_tools
install_lua_ls
npm_install_globals
install_ansible

log "Done. Executables are in ${BIN}"
printf '%s\n' \
  "gopls goimports gofumpt shfmt dlv golangci-lint golangci-lint-langserver" \
  "sqls helm_ls terraform-ls terraform helm kubectl ansible ansible-lint" \
  "yaml-language-server vscode-json-language-server docker-langserver" \
  "docker-compose-langserver ansible-language-server bash-language-server" \
  "lua-language-server" |
  tr ' ' '\n' | while read -r exe; do
    [[ -z "$exe" ]] && continue
    if have "$exe"; then
      printf '  ✓ %s\n' "$exe"
    else
      printf '  ✗ %s\n' "$exe"
    fi
  done
