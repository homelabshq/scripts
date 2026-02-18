#!/usr/bin/env bash
# install-deps.sh — Universal installer for charmbracelet/gum
# Supports: Debian/Ubuntu, Fedora/RHEL/CentOS, Arch, Alpine, macOS, openSUSE
# Fallback: binary install from GitHub releases

set -euo pipefail

GUM_VERSION="0.14.5"  # Pinned version; update as needed
GUM_REPO="charmbracelet/gum"

# ─── Helpers ─────────────────────────────────────────────────────────────────
log()    { echo "[•] $*"; }
ok()     { echo "[✔] $*"; }
warn()   { echo "[!] $*" >&2; }
err()    { echo "[✘] $*" >&2; exit 1; }

need_sudo() {
  if [[ $EUID -ne 0 ]]; then
    if command -v sudo &>/dev/null; then
      echo "sudo"
    else
      err "This step requires root. Run as root or install sudo."
    fi
  fi
}

SUDO="$(need_sudo)"

# ─── OS / arch detection ──────────────────────────────────────────────────────
detect_os() {
  OS=""
  DISTRO=""
  PKG_MANAGER=""
  ARCH="$(uname -m)"

  case "$ARCH" in
    x86_64)           ARCH_GO="amd64"; ARCH_DEB="amd64"; ARCH_RPM="x86_64" ;;
    aarch64|arm64)    ARCH_GO="arm64"; ARCH_DEB="arm64"; ARCH_RPM="aarch64" ;;
    armv7l|armhf)     ARCH_GO="armv7"; ARCH_DEB="armhf"; ARCH_RPM="armhfp"  ;;
    i386|i686)        ARCH_GO="386";   ARCH_DEB="i386";  ARCH_RPM="i386"    ;;
    *)                ARCH_GO="$ARCH"; ARCH_DEB="$ARCH"; ARCH_RPM="$ARCH"   ;;
  esac

  if [[ "$(uname -s)" == "Darwin" ]]; then
    OS="macos"
    return
  fi

  if [[ -f /etc/os-release ]]; then
    # shellcheck disable=SC1091
    source /etc/os-release
    DISTRO="${ID:-}"
    DISTRO_LIKE="${ID_LIKE:-}"
  elif [[ -f /etc/arch-release ]]; then
    DISTRO="arch"
  elif [[ -f /etc/alpine-release ]]; then
    DISTRO="alpine"
  fi

  DISTRO="${DISTRO,,}"
  DISTRO_LIKE="${DISTRO_LIKE,,}"

  case "$DISTRO" in
    ubuntu|debian|linuxmint|pop|kali|elementary|raspbian)
      OS="debian" ;;
    fedora)
      OS="fedora" ;;
    rhel|centos|almalinux|rocky|ol)
      OS="rhel" ;;
    arch|manjaro|endeavouros|garuda)
      OS="arch" ;;
    alpine)
      OS="alpine" ;;
    opensuse*|sles)
      OS="opensuse" ;;
    void)
      OS="void" ;;
    *)
      # Fallback: check ID_LIKE
      if [[ "$DISTRO_LIKE" == *"debian"* || "$DISTRO_LIKE" == *"ubuntu"* ]]; then
        OS="debian"
      elif [[ "$DISTRO_LIKE" == *"rhel"* || "$DISTRO_LIKE" == *"fedora"* ]]; then
        OS="rhel"
      elif [[ "$DISTRO_LIKE" == *"arch"* ]]; then
        OS="arch"
      else
        OS="unknown"
      fi
      ;;
  esac
}

# ─── Already installed? ───────────────────────────────────────────────────────
check_already_installed() {
  if command -v gum &>/dev/null; then
    local installed_ver
    installed_ver=$(gum --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || echo "unknown")
    ok "gum is already installed (version: $installed_ver)"
    exit 0
  fi
}

# ─── macOS via Homebrew ───────────────────────────────────────────────────────
install_macos() {
  if command -v brew &>/dev/null; then
    log "Installing gum via Homebrew..."
    brew install gum
  else
    log "Homebrew not found. Installing Homebrew first..."
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    brew install gum
  fi
}

# ─── Debian/Ubuntu ───────────────────────────────────────────────────────────
install_debian() {
  log "Installing gum via charm apt repository..."
  $SUDO mkdir -p /etc/apt/keyrings
  curl -fsSL https://repo.charm.sh/apt/gpg.key \
    | $SUDO gpg --dearmor --yes -o /etc/apt/keyrings/charm.gpg
  echo "deb [signed-by=/etc/apt/keyrings/charm.gpg] https://repo.charm.sh/apt/ * *" \
    | $SUDO tee /etc/apt/sources.list.d/charm.list > /dev/null
  $SUDO apt-get update -qq
  $SUDO apt-get install -y gum
}

# ─── Fedora ───────────────────────────────────────────────────────────────────
install_fedora() {
  log "Installing gum via charm yum repository..."
  echo '[charm]
name=Charm
baseurl=https://repo.charm.sh/yum/
enabled=1
gpgcheck=1
gpgkey=https://repo.charm.sh/yum/gpg.key' | $SUDO tee /etc/yum.repos.d/charm.repo > /dev/null
  $SUDO dnf install -y gum
}

# ─── RHEL/CentOS ─────────────────────────────────────────────────────────────
install_rhel() {
  log "Installing gum via charm yum repository..."
  echo '[charm]
name=Charm
baseurl=https://repo.charm.sh/yum/
enabled=1
gpgcheck=1
gpgkey=https://repo.charm.sh/yum/gpg.key' | $SUDO tee /etc/yum.repos.d/charm.repo > /dev/null
  if command -v dnf &>/dev/null; then
    $SUDO dnf install -y gum
  else
    $SUDO yum install -y gum
  fi
}

# ─── Arch Linux ───────────────────────────────────────────────────────────────
install_arch() {
  log "Installing gum via pacman..."
  $SUDO pacman -Sy --noconfirm gum
}

# ─── Alpine Linux ─────────────────────────────────────────────────────────────
install_alpine() {
  log "Installing gum via apk (community repo)..."
  # Ensure community repo is enabled
  if ! grep -q "community" /etc/apk/repositories 2>/dev/null; then
    local ver
    ver=$(cat /etc/alpine-release | cut -d'.' -f1,2)
    echo "https://dl-cdn.alpinelinux.org/alpine/v${ver}/community" \
      | $SUDO tee -a /etc/apk/repositories > /dev/null
  fi
  $SUDO apk update -q
  $SUDO apk add --no-progress gum || install_binary  # fallback if not in repo yet
}

# ─── openSUSE ─────────────────────────────────────────────────────────────────
install_opensuse() {
  log "Installing gum via charm rpm repository..."
  $SUDO zypper addrepo --gpgcheck --refresh \
    https://repo.charm.sh/yum/ charm 2>/dev/null || true
  $SUDO zypper install -y gum
}

# ─── Void Linux ───────────────────────────────────────────────────────────────
install_void() {
  log "Installing gum via xbps..."
  $SUDO xbps-install -Sy gum || install_binary
}

# ─── Binary fallback ─────────────────────────────────────────────────────────
install_binary() {
  log "Falling back to binary install from GitHub releases (v${GUM_VERSION})..."

  local os_name
  case "$(uname -s)" in
    Linux)  os_name="Linux"  ;;
    Darwin) os_name="Darwin" ;;
    *)      err "Unsupported OS for binary install: $(uname -s)" ;;
  esac

  local filename="gum_${GUM_VERSION}_${os_name}_${ARCH_GO}.tar.gz"
  local url="https://github.com/${GUM_REPO}/releases/download/v${GUM_VERSION}/${filename}"
  local tmpdir
  tmpdir=$(mktemp -d)

  log "Downloading $filename..."
  curl -fsSL "$url" -o "${tmpdir}/${filename}" \
    || err "Download failed. Check your internet connection or the version: $url"

  log "Extracting..."
  tar -xzf "${tmpdir}/${filename}" -C "$tmpdir"

  local install_dir="/usr/local/bin"
  $SUDO install -m 755 "${tmpdir}/gum" "${install_dir}/gum"
  rm -rf "$tmpdir"

  ok "gum installed to ${install_dir}/gum"
}

# ─── Verify ──────────────────────────────────────────────────────────────────
verify() {
  if command -v gum &>/dev/null; then
    local ver
    ver=$(gum --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || echo "unknown")
    ok "gum installed successfully! (version: $ver)"
  else
    err "Installation seemed to succeed but 'gum' not found in PATH. You may need to restart your shell."
  fi
}

# ─── Main ────────────────────────────────────────────────────────────────────
main() {
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo "  🍬 gum installer — charmbracelet/gum"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

  check_already_installed
  detect_os

  log "Detected OS: ${DISTRO:-$OS} (${ARCH})"

  case "$OS" in
    macos)    install_macos   ;;
    debian)   install_debian  ;;
    fedora)   install_fedora  ;;
    rhel)     install_rhel    ;;
    arch)     install_arch    ;;
    alpine)   install_alpine  ;;
    opensuse) install_opensuse ;;
    void)     install_void    ;;
    *)
      warn "Unknown distro '$DISTRO'. Attempting binary install..."
      install_binary
      ;;
  esac

  verify
}

main "$@"