#!/usr/bin/env bash
# Complete installer for this Neovim configuration.
#
#   sudo bash install.sh
#
# What it does:
#   1. installs Neovim (official release tarball) if missing/too old
#   2. links this repository to ~/.config/nvim
#   3. links omp/lsp.json into ~/.omp/agent/lsp.json
#   4. creates the Python provider venv (pynvim)
#   5. installs Go/DevOps tools and language servers
#   6. installs lazy.nvim plugins
#   7. installs every configured Treesitter parser
#
# Environment flags:
#   PREFIX=/usr/local          install prefix (falls back to ~/.local)
#   NVIM_VERSION=0.12.7        Neovim release to install
#   SKIP_TOOLS=1               skip Go/DevOps tools
#   SKIP_PLUGINS=1             skip plugin installation
#   SKIP_PARSERS=1             skip Treesitter parsers
#   SKIP_CONFIG_LINK=1         keep ~/.config/nvim untouched
#   SKIP_OMP=1                 skip omp/lsp.json link
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

PREFIX="${PREFIX:-/usr/local}"
NVIM_VERSION="${NVIM_VERSION:-0.12.7}"
SKIP_TOOLS="${SKIP_TOOLS:-0}"
SKIP_PLUGINS="${SKIP_PLUGINS:-0}"
SKIP_PARSERS="${SKIP_PARSERS:-0}"
SKIP_CONFIG_LINK="${SKIP_CONFIG_LINK:-0}"
SKIP_OMP="${SKIP_OMP:-0}"

OS="$(uname -s)"
ARCH="$(uname -m)"

log() { printf '\n==> %s\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }
die() { echo "ERROR: $*" >&2; exit 1; }

if [[ "$OS" != "Linux" ]]; then
  die "This installer supports Linux. On macOS use Homebrew (see docs/go-devops.md)."
fi

case "$ARCH" in
  x86_64 | amd64) ARCH=amd64 ;;
  aarch64 | arm64) ARCH=arm64 ;;
  *) die "Unsupported architecture: $ARCH" ;;
esac

if [[ ! -w "$PREFIX" ]]; then
  PREFIX="${HOME}/.local"
  echo "No write access to /usr/local, using ${PREFIX}" >&2
fi

BIN="${PREFIX}/bin"
mkdir -p "$BIN"
export PATH="${BIN}:${PATH}"

apt_install() {
  if ! have apt-get; then
    die "Missing dependencies: $*"
  fi
  if [[ "$(id -u)" -ne 0 ]]; then
    die "Missing dependencies ($*). Re-run with sudo, or install them manually."
  fi
  DEBIAN_FRONTEND=noninteractive apt-get update -qq
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$@"
}

log "Checking base dependencies"
missing=()
for dep in curl tar unzip jq git python3; do
  have "$dep" || missing+=("$dep")
done
have xz || missing+=(xz-utils)
have rg || missing+=(ripgrep)
have cc || missing+=(gcc)
have make || missing+=(make)
venv_check="$(mktemp -d)"
if ! python3 -m venv "${venv_check}/v" >/dev/null 2>&1; then
  missing+=(python3-venv)
fi
rm -rf "$venv_check"
if [[ ${#missing[@]} -gt 0 ]]; then
  apt_install "${missing[@]}"
fi

version_ge() {
  [[ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" == "$2" ]]
}

install_neovim() {
  local current=""
  if have nvim; then
    current="$(nvim --version 2>/dev/null | head -1 | awk '{print $2}' | sed 's/^v//' || true)"
  fi

  if [[ -n "$current" ]] && version_ge "$current" "$NVIM_VERSION"; then
    log "Neovim ${current} already installed"
    return
  fi

  local asset nvim_home work
  case "$ARCH" in
    amd64) asset="x86_64" ;;
    arm64) asset="arm64" ;;
  esac
  nvim_home="${NVIM_HOME:-${PREFIX}/opt/nvim}"
  work="$(mktemp -d)"

  log "Installing Neovim ${NVIM_VERSION}"
  curl -fL --retry 5 --retry-delay 2 -o "${work}/nvim.tar.gz" \
    "https://github.com/neovim/neovim/releases/download/v${NVIM_VERSION}/nvim-linux-${asset}.tar.gz"

  rm -rf "$nvim_home"
  mkdir -p "$nvim_home"
  tar -C "$nvim_home" --strip-components=1 -xzf "${work}/nvim.tar.gz"
  ln -sfn "${nvim_home}/bin/nvim" "${BIN}/nvim"
  rm -rf "$work"
  hash -r
  nvim --version | head -1
}

link_config() {
  local config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
  mkdir -p "$(dirname "$config_dir")"

  if [[ "$(readlink -f "$config_dir" 2>/dev/null || true)" == "$ROOT" ]]; then
    log "Neovim config already linked to ${ROOT}"
    return
  fi

  if [[ -e "$config_dir" || -L "$config_dir" ]]; then
    local backup
    backup="${config_dir}.bak.$(date +%Y%m%d-%H%M%S)"
    log "Backing up existing config to ${backup}"
    mv "$config_dir" "$backup"
  fi

  log "Linking ${config_dir} -> ${ROOT}"
  ln -sfn "$ROOT" "$config_dir"
}

link_omp() {
  [[ -f "${ROOT}/omp/lsp.json" ]] || return
  local omp_dir="${HOME}/.omp/agent"
  local omp_file="${omp_dir}/lsp.json"
  mkdir -p "$omp_dir"

  if [[ "$(readlink -f "$omp_file" 2>/dev/null || true)" == "${ROOT}/omp/lsp.json" ]]; then
    log "OMP LSP config already linked"
    return
  fi

  if [[ -e "$omp_file" || -L "$omp_file" ]]; then
    local backup
    backup="${omp_file}.bak.$(date +%Y%m%d-%H%M%S)"
    log "Backing up existing OMP LSP config to ${backup}"
    mv "$omp_file" "$backup"
  fi

  log "Linking ${omp_file} -> ${ROOT}/omp/lsp.json"
  ln -sfn "${ROOT}/omp/lsp.json" "$omp_file"
}

setup_python() {
  log "Setting up Python provider"
  if [[ ! -x "${ROOT}/.venv/bin/python3" ]]; then
    python3 -m venv "${ROOT}/.venv"
  fi
  "${ROOT}/.venv/bin/pip" install -q --upgrade pip pynvim
}

install_lazygit() {
  have lazygit && return

  if have apt-get && [[ "$(id -u)" -eq 0 ]] && apt-cache show lazygit >/dev/null 2>&1; then
    apt_install lazygit
    have lazygit && return
  fi

  local tag version asset_arch work
  tag="$(curl -fsSL https://api.github.com/repos/jesseduffield/lazygit/releases/latest | jq -r .tag_name)"
  version="${tag#v}"
  case "$ARCH" in
    amd64) asset_arch="x86_64" ;;
    arm64) asset_arch="arm64" ;;
  esac
  work="$(mktemp -d)"

  log "Installing lazygit ${version}"
  curl -fL --retry 5 -o "${work}/lazygit.tar.gz" \
    "https://github.com/jesseduffield/lazygit/releases/download/${tag}/lazygit_${version}_Linux_${asset_arch}.tar.gz"
  tar -C "$work" -xzf "${work}/lazygit.tar.gz"
  install -m 0755 "${work}/lazygit" "${BIN}/lazygit"
  rm -rf "$work"
}

install_plugins() {
  log "Installing lazy.nvim plugins (first run may take several minutes)"
  local logfile
  logfile="$(mktemp)"
  if ! nvim --headless "+Lazy install" +qa >"$logfile" 2>&1; then
    tail -50 "$logfile" >&2
    rm -f "$logfile"
    die "Plugin installation failed"
  fi
  rm -f "$logfile"
}

install_parsers() {
  log "Installing Treesitter parsers"
  nvim --headless "+lua
local langs = vim.g.treesitter_langs or {}
local parsers = {}
for _, ft in ipairs(langs) do
  local lang = vim.treesitter.language.get_lang(ft)
  if lang then parsers[lang] = true end
end
local list = vim.tbl_keys(parsers)
local task = require('nvim-treesitter').install(list)
local ok, err = task:pwait(900000)
if not ok then error(err) end
print('Treesitter parsers ready: ' .. table.concat(list, ', '))
" +qa
}

install_neovim

if [[ "$SKIP_CONFIG_LINK" != "1" ]]; then
  link_config
fi
if [[ "$SKIP_OMP" != "1" ]]; then
  link_omp
fi

setup_python

if [[ "$SKIP_TOOLS" != "1" ]]; then
  log "Installing Go/DevOps tools and language servers"
  PREFIX="$PREFIX" bash "${ROOT}/docs/install-go-devops-tools.sh"
fi

install_lazygit

if [[ "$SKIP_PLUGINS" != "1" ]]; then
  install_plugins
fi
if [[ "$SKIP_PARSERS" != "1" ]]; then
  install_parsers
fi

log "Done"
printf 'Neovim: %s\n' "$(command -v nvim || echo missing)"
printf 'Config: %s\n' "$(readlink -f "${XDG_CONFIG_HOME:-$HOME/.config}/nvim" 2>/dev/null || echo missing)"
printf 'OMP:    %s\n' "$(readlink -f "$HOME/.omp/agent/lsp.json" 2>/dev/null || echo missing)"
printf 'Start Neovim with: nvim\n'
