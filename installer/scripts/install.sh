#!/bin/bash

# Define installer directory early
INSTALLER_DIR="$(dirname "$(realpath "$0")")"

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Print colored status messages
log_info() { echo -e "${GREEN}[INFO]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

# Configuration variables
INSTALL_DIR="/opt/kiosk"
CONFIG_DIR="/etc/kiosk"
USER_NAME="$(whoami)"

# Input validation functions (import from pre-install.sh or define here)
validate_username() {
    local username="$1"
    if [[ -z "$username" ]]; then
        echo "Error: Username cannot be empty" >&2
        return 1
    fi
    if [[ ! "$username" =~ ^[a-zA-Z_][a-zA-Z0-9_-]*$ ]]; then
        echo "Error: Username must start with a letter or underscore, and contain only letters, numbers, underscores, or hyphens" >&2
        return 1
    fi
    if [[ ${#username} -lt 3 || ${#username} -gt 32 ]]; then
        echo "Error: Username must be between 3 and 32 characters" >&2
        return 1
    fi
    return 0
}

validate_app_name() {
    local appname="$1"
    if [[ -z "$appname" ]]; then
        echo "Error: Application name cannot be empty" >&2
        return 1
    fi
    if [[ ! "$appname" =~ ^[a-zA-Z0-9_-]+$ ]]; then
        echo "Error: Application name can only contain letters, numbers, underscores, and hyphens" >&2
        return 1
    fi
    if [[ ${#appname} -lt 1 || ${#appname} -gt 64 ]]; then
        echo "Error: Application name must be between 1 and 64 characters" >&2
        return 1
    fi
    return 0
}

validate_password() {
    local password="$1"
    if [[ -z "$password" ]]; then
        echo "Error: Password cannot be empty" >&2
        return 1
    fi
    if [[ ${#password} -lt 4 ]]; then
        echo "Error: Password must be at least 4 characters long" >&2
        return 1
    fi
    return 0
}

# Prompt for credentials with validation
get_credentials() {
    local max_attempts=5
    local attempt=1
    
    while [ $attempt -le $max_attempts ]; do
        read -rp "Enter the kiosk application username (3-32 chars, letters/numbers/underscore/hyphen): " APP_USER
        
        if validate_username "$APP_USER"; then
            break
        else
            ((attempt++))
            if [ $attempt -le $max_attempts ]; then
                echo "Attempt $((attempt-1)) of $max_attempts. Please try again."
            fi
        fi
    done
    
    if [ $attempt -gt $max_attempts ]; then
        log_error "Maximum username entry attempts reached. Exiting."
        exit 1
    fi
    
    attempt=1
    while [ $attempt -le $max_attempts ]; do
        read -rsp "Enter the kiosk application password (min 4 characters): " APP_PASS
        echo ""
        
        if validate_password "$APP_PASS"; then
            # Confirm password
            read -rsp "Confirm password: " APP_PASS_CONFIRM
            echo ""
            
            if [[ "$APP_PASS" == "$APP_PASS_CONFIRM" ]]; then
                break
            else
                log_error "Passwords do not match. Please try again."
                ((attempt++))
                if [ $attempt -le $max_attempts ]; then
                    echo "Attempt $((attempt-1)) of $max_attempts. Please try again."
                fi
                continue
            fi
        else
            ((attempt++))
            if [ $attempt -le $max_attempts ]; then
                echo "Attempt $((attempt-1)) of $max_attempts. Please try again."
            fi
        fi
    done
    
    if [ $attempt -gt $max_attempts ]; then
        log_error "Maximum password entry attempts reached. Exiting."
        exit 1
    fi
    
    attempt=1
    while [ $attempt -le $max_attempts ]; do
        read -rp "Enter the kiosk application name (1-64 chars, letters/numbers/underscore/hyphen): " APP_NAME
        
        if validate_app_name "$APP_NAME"; then
            break
        else
            ((attempt++))
            if [ $attempt -le $max_attempts ]; then
                echo "Attempt $((attempt-1)) of $max_attempts. Please try again."
            fi
        fi
    done
    
    if [ $attempt -gt $max_attempts ]; then
        log_error "Maximum application name entry attempts reached. Exiting."
        exit 1
    fi
}

# Get validated credentials
get_credentials

# Save credentials
sudo mkdir -p "$CONFIG_DIR"
echo "$APP_USER" | sudo tee "$CONFIG_DIR/user" > /dev/null
echo "$APP_PASS" | sudo tee "$CONFIG_DIR/pass" > /dev/null
echo "$APP_NAME" | sudo tee "$CONFIG_DIR/appname" > /dev/null

# Pre-installation checks
run_pre_install() {
    log_info "Running pre-installation checks..."
    if ! bash "$INSTALLER_DIR/pre-install.sh"; then
        log_error "Pre-installation checks failed"
        exit 1
    fi
}

# Framework selection
select_framework() {
    echo -e "\nSelect UI Framework:" >&2
    echo "1) Qt C++ (Feature-rich)" >&2
    echo "2) LVGL (Embedded-focused)" >&2

    while true; do
        read -p "Enter choice [1-2]: " choice
        case $choice in
            1) echo "qt"; return ;;
            2) echo "lvgl"; return ;;
            *) echo "Invalid choice. Please select 1-2." >&2 ;;
        esac
    done
}

# Setup directories
setup_directories() {
    log_info "Creating installation directories..."
    sudo mkdir -p "$INSTALL_DIR" "$CONFIG_DIR"
    sudo chown "$USER_NAME:$USER_NAME" "$INSTALL_DIR" "$CONFIG_DIR"
}

# Install dependencies
install_framework_deps() {
    local framework=$1
    log_info "Installing $framework dependencies..."

    if ! bash "$INSTALLER_DIR/dependency-checker.sh" "$framework"; then
        log_error "Failed to install $framework dependencies"
        exit 1
    fi
}

# Auto-login configuration
setup_autologin() {
    local login_user
    login_user=$(cat "$CONFIG_DIR/user")

    sudo mkdir -p /etc/systemd/system/getty@tty1.service.d
    sudo tee /etc/systemd/system/getty@tty1.service.d/override.conf > /dev/null <<EOF
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin $login_user --noclear %I \$TERM
EOF

    log_info "Auto-login configured for user: $login_user"
}

# Kiosk service setup
setup_kiosk_service() {
    local framework=$1
    log_info "Setting up kiosk systemd service..."

    sudo cp "$INSTALLER_DIR/../config/kiosk.service" /etc/systemd/system/kiosk.service
    sudo sed -i "s/%USER%/$USER_NAME/g" /etc/systemd/system/kiosk.service

    sudo cp "$INSTALLER_DIR/../config/launchers/${framework}-launcher.sh" /usr/local/bin/kiosk-launcher.sh
    sudo chmod +x /usr/local/bin/kiosk-launcher.sh
}

# Build application
build_application() {
    local framework=$1
    log_info "Building $framework application..."
    
    local src_dir="$INSTALLER_DIR/../../src/${framework}-app"
    
    if [ ! -d "$src_dir" ]; then
        log_error "Source directory not found: $src_dir"
        exit 1
    fi

    cd "$src_dir" || exit 1
    
    # Clean previous build
    rm -rf build
    mkdir -p build
    cd build || exit 1

    # Run CMake and Make
    if ! cmake ..; then
        log_error "CMake configuration failed"
        exit 1
    fi

    if ! make -j$(nproc); then
        log_error "Build failed"
        exit 1
    fi
    
    log_info "Build successful"
}

# Deploy application
deploy_application() {
    local framework=$1
    log_info "Deploying application to $INSTALL_DIR/$APP_NAME..."

    local build_dir="$INSTALLER_DIR/../../src/${framework}-app/build"
    local target_dir="$INSTALL_DIR/$APP_NAME"
    
    sudo mkdir -p "$target_dir"
    
    # Copy artifacts based on framework
    if [ "$framework" == "qt" ]; then
        # Assuming binary name is 'qt-app' based on standard CMakeLists
        if [ -f "$build_dir/qt-app" ]; then
            sudo cp "$build_dir/qt-app" "$target_dir/"
        else
            log_error "Compiled binary 'qt-app' not found"
            exit 1
        fi
    elif [ "$framework" == "lvgl" ]; then
        if [ -f "$build_dir/lvgl-app" ]; then
             sudo cp "$build_dir/lvgl-app" "$target_dir/"
        else
             log_error "Compiled binary 'lvgl-app' not found"
             exit 1
        fi
    fi
    
    sudo chown -R "$USER_NAME:$USER_NAME" "$target_dir"
    sudo chmod +x "$target_dir"/*
}

# Setup Plymouth splash
setup_plymouth() {
    log_info "Setting up Plymouth boot splash..."
    chmod +x "$INSTALLER_DIR/../plymouth/setup-plymouth.sh"
    bash "$INSTALLER_DIR/../plymouth/setup-plymouth.sh"
}

# Main process
main() {
    log_info "Starting kiosk installation..."

    run_pre_install

    framework=$(select_framework)
    log_info "Selected framework: $framework"

    setup_directories
    install_framework_deps "$framework"
    build_application "$framework"
    deploy_application "$framework"
    setup_autologin
    setup_kiosk_service "$framework"
    setup_plymouth

    log_info "Installation completed successfully."
    log_info "Please run post-install.sh to complete the setup."
}

# Run installation
main
