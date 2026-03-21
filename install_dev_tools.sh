#!/usr/bin/env bash
# =============================================================================
# install_dev_tools.sh — Automated DevOps & ML environment setup
# Idempotent: safe to run multiple times
# Log: ./install.log
# =============================================================================

set -euo pipefail

# ── Constants ─────────────────────────────────────────────────────────────────
LOG_FILE="$(pwd)/install.log"
MIN_PYTHON_MAJOR=3
MIN_PYTHON_MINOR=9
PYENV_ROOT="${PYENV_ROOT:-$HOME/.pyenv}"
PYENV_PYTHON_VERSION="3.11.9"

# ── Colours ───────────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; BOLD='\033[1m'; RESET='\033[0m'

# ── Logging ───────────────────────────────────────────────────────────────────
log() {
    local level="$1"; shift
    local msg="$*"
    local ts; ts="$(date '+%Y-%m-%d %H:%M:%S')"
    echo "${ts} [${level}] ${msg}" >> "$LOG_FILE"
    case "$level" in
        INFO)    echo -e "${GREEN}[INFO]${RESET}  ${msg}" ;;
        WARN)    echo -e "${YELLOW}[WARN]${RESET}  ${msg}" ;;
        ERROR)   echo -e "${RED}[ERROR]${RESET} ${msg}" ;;
        SECTION) echo -e "\n${CYAN}${BOLD}>>> ${msg}${RESET}" ;;
    esac
}

# ── Helpers ───────────────────────────────────────────────────────────────────
command_exists() { command -v "$1" &>/dev/null; }

require_root() {
    if [[ $EUID -ne 0 ]]; then
        log ERROR "This script must be run as root (use sudo)."
        exit 1
    fi
}

apt_install() {
    log INFO "apt-get install: $*"
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "$@" \
        >> "$LOG_FILE" 2>&1
}

apt_update_once() {
    if [[ -z "${_APT_UPDATED:-}" ]]; then
        log INFO "Updating apt package lists..."
        apt-get update -qq >> "$LOG_FILE" 2>&1
        _APT_UPDATED=1
    fi
}

version_ge() {
    # version_ge <actual_version> <min_version>  →  true if actual >= min
    printf '%s\n%s\n' "$2" "$1" | sort -V -C
}

print_version_report() {
    log SECTION "Installed tool versions"
    local tools=(
        "docker:docker --version"
        "docker compose:docker compose version"
        "python:python3 --version"
        "pip:pip3 --version"
        "django:python3 -c 'import django; print(django.__version__)'"
        "torch:python3 -c 'import torch; print(torch.__version__)'"
        "torchvision:python3 -c 'import torchvision; print(torchvision.__version__)'"
        "pillow:python3 -c 'from PIL import Image; import PIL; print(PIL.__version__)'"
    )
    for entry in "${tools[@]}"; do
        local name="${entry%%:*}"
        local cmd="${entry#*:}"
        local ver line
        if ver=$(eval "$cmd" 2>/dev/null); then
            line="$(printf "  %-20s %s" "$name" "$ver")"
            log INFO "$line"
        else
            line="$(printf "  %-20s NOT FOUND" "$name")"
            log WARN "$line"
        fi
    done
}

# =============================================================================
# 1. Docker
# =============================================================================
install_docker() {
    log SECTION "Docker"

    if command_exists docker; then
        local ver; ver="$(docker --version 2>/dev/null)"
        log INFO "Docker already installed: ${ver}"
        return
    fi

    log INFO "Installing Docker..."
    apt_update_once
    apt_install ca-certificates curl gnupg lsb-release

    # Add Docker's official GPG key (idempotent)
    install -m 0755 -d /etc/apt/keyrings
    if [[ ! -f /etc/apt/keyrings/docker.gpg ]]; then
        curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
            | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
        chmod a+r /etc/apt/keyrings/docker.gpg
    fi

    # Add repository (idempotent)
    if [[ ! -f /etc/apt/sources.list.d/docker.list ]]; then
        echo \
          "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
https://download.docker.com/linux/ubuntu \
$(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
          > /etc/apt/sources.list.d/docker.list
        apt-get update -qq >> "$LOG_FILE" 2>&1
    fi

    apt_install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

    # Enable & start service
    systemctl enable docker  >> "$LOG_FILE" 2>&1 || true
    systemctl start  docker  >> "$LOG_FILE" 2>&1 || true

    # Allow current non-root user to use Docker
    if [[ -n "${SUDO_USER:-}" ]]; then
        usermod -aG docker "$SUDO_USER" && \
            log INFO "Added '${SUDO_USER}' to docker group (re-login required)."
    fi

    log INFO "Docker installed: $(docker --version)"
}

# =============================================================================
# 2. Docker Compose (plugin — comes with Docker; also check standalone)
# =============================================================================
install_docker_compose() {
    log SECTION "Docker Compose"

    # docker compose (plugin)
    if docker compose version &>/dev/null 2>&1; then
        log INFO "Docker Compose plugin already available: $(docker compose version)"
        return
    fi

    # Fallback: standalone docker-compose binary
    if command_exists docker-compose; then
        log INFO "Standalone docker-compose found: $(docker-compose --version)"
        return
    fi

    log INFO "Installing Docker Compose plugin..."
    apt_update_once
    apt_install docker-compose-plugin
    log INFO "Docker Compose installed: $(docker compose version)"
}

# =============================================================================
# 3. Python >= 3.9
# =============================================================================
install_python() {
    log SECTION "Python (>= ${MIN_PYTHON_MAJOR}.${MIN_PYTHON_MINOR})"

    # Check existing python3
    if command_exists python3; then
        local py_ver; py_ver="$(python3 -c 'import sys; print("{}.{}".format(*sys.version_info[:2]))')"
        if version_ge "$py_ver" "${MIN_PYTHON_MAJOR}.${MIN_PYTHON_MINOR}"; then
            log INFO "Python ${py_ver} already satisfies >= ${MIN_PYTHON_MAJOR}.${MIN_PYTHON_MINOR}."
            return
        fi
        log WARN "Python ${py_ver} is below minimum. Will install newer version."
    fi

    # Try distro package first
    apt_update_once
    apt_install python3 python3-dev python3-venv build-essential

    local py_ver; py_ver="$(python3 -c 'import sys; print("{}.{}".format(*sys.version_info[:2]))')"
    if version_ge "$py_ver" "${MIN_PYTHON_MAJOR}.${MIN_PYTHON_MINOR}"; then
        log INFO "Python ${py_ver} installed via apt."
        return
    fi

    # Fallback: pyenv
    log WARN "apt Python too old (${py_ver}). Installing via pyenv..."
    _install_via_pyenv
}

_install_via_pyenv() {
    # Dependencies for building CPython
    apt_install make build-essential libssl-dev zlib1g-dev libbz2-dev \
        libreadline-dev libsqlite3-dev wget curl llvm libncursesw5-dev \
        xz-utils tk-dev libxml2-dev libxmlsec1-dev libffi-dev liblzma-dev git

    if [[ ! -d "$PYENV_ROOT" ]]; then
        log INFO "Cloning pyenv..."
        git clone https://github.com/pyenv/pyenv.git "$PYENV_ROOT" >> "$LOG_FILE" 2>&1
    else
        log INFO "pyenv already cloned at ${PYENV_ROOT}."
    fi

    export PATH="${PYENV_ROOT}/bin:${PATH}"
    eval "$(pyenv init -)" 2>/dev/null || true

    if ! pyenv versions --bare | grep -qx "$PYENV_PYTHON_VERSION"; then
        log INFO "Building Python ${PYENV_PYTHON_VERSION} with pyenv (this may take a while)..."
        pyenv install "$PYENV_PYTHON_VERSION" >> "$LOG_FILE" 2>&1
    else
        log INFO "pyenv Python ${PYENV_PYTHON_VERSION} already built."
    fi

    pyenv global "$PYENV_PYTHON_VERSION"

    # Persist pyenv in profile
    local profile="/etc/profile.d/pyenv.sh"
    if [[ ! -f "$profile" ]]; then
        cat > "$profile" <<'EOF'
export PYENV_ROOT="$HOME/.pyenv"
export PATH="$PYENV_ROOT/bin:$PATH"
eval "$(pyenv init -)"
EOF
        log INFO "pyenv profile written to ${profile}."
    fi

    log INFO "Python $(python3 --version) installed via pyenv."
}

# =============================================================================
# 4. pip
# =============================================================================
install_pip() {
    log SECTION "pip"

    if command_exists pip3; then
        log INFO "pip already installed: $(pip3 --version)"
    else
        log INFO "Installing pip..."
        apt_update_once
        apt_install python3-pip
    fi

    # Upgrade pip (idempotent)
    log INFO "Ensuring pip is up-to-date..."
    python3 -m pip install --quiet --upgrade pip >> "$LOG_FILE" 2>&1
    log INFO "pip version: $(pip3 --version)"
}

# =============================================================================
# 5. Python libraries: Django, torch, torchvision, pillow
# =============================================================================
install_python_libs() {
    log SECTION "Python libraries (Django, torch, torchvision, pillow)"

    local libs=("django" "torch" "torchvision" "pillow")
    local to_install=()

    for lib in "${libs[@]}"; do
        local import_name="$lib"
        [[ "$lib" == "pillow" ]] && import_name="PIL"

        if python3 -c "import ${import_name}" 2>/dev/null; then
            log INFO "${lib} already installed — skipping."
        else
            to_install+=("$lib")
        fi
    done

    if [[ ${#to_install[@]} -eq 0 ]]; then
        log INFO "All Python libraries are already installed."
        return
    fi

    log INFO "Installing: ${to_install[*]}"
    python3 -m pip install --quiet "${to_install[@]}" >> "$LOG_FILE" 2>&1
    log INFO "Done installing Python libraries."
}

# =============================================================================
# Main
# =============================================================================
main() {
    echo -e "${BOLD}============================================================${RESET}"
    echo -e "${BOLD}   DevOps & ML Environment Setup                           ${RESET}"
    echo -e "${BOLD}============================================================${RESET}"
    echo    "Log file: ${LOG_FILE}"
    echo

    require_root

    {
        echo "============================================================"
        echo " Run started at $(date)"
        echo "============================================================"
    } >> "$LOG_FILE"

    install_docker
    install_docker_compose
    install_python
    install_pip
    install_python_libs

    print_version_report

    echo
    log INFO "Setup complete. Full log: ${LOG_FILE}"
    echo -e "${BOLD}============================================================${RESET}"
}

main "$@"
