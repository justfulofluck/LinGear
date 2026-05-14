#!/bin/bash

# Input validation functions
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

validate_confirm() {
    local confirm="$1"
    confirm="${confirm,,}"  # Convert to lowercase
    if [[ "$confirm" =~ ^(y|yes|n|no)$ ]]; then
        return 0
    fi
    return 1
}

echo "=== Pre-installation System Check ==="

check_os() {
    if [ -f /etc/os-release ]; then
        . /etc/os-release
        echo "Detected OS: $NAME $VERSION_ID"
        
        # Validate OS version
        case "$ID" in
            ubuntu)
                if [[ ! "$VERSION_ID" =~ ^(20\.04|22\.04|24\.04)$ ]]; then
                    echo "Warning: Ubuntu version $VERSION_ID may not be fully supported. Recommended: 20.04, 22.04, or 24.04"
                fi
                ;;
            debian)
                if [[ ! "$VERSION_ID" =~ ^(11|12)$ ]]; then
                    echo "Warning: Debian version $VERSION_ID may not be fully supported. Recommended: 11 or 12"
                fi
                ;;
            *)
                echo "Warning: Unsupported OS '$ID'. This script is designed for Ubuntu and Debian."
                ;;
        esac
    else
        echo "Warning: Unable to determine OS version"
    fi
}

check_dependencies() {
  local deps=("python3" "git" "cmake" "gcc" "g++")
  local missing_deps=()
  local max_attempts=3
  local attempt=1
  
  echo -e "\nChecking basic dependencies..."
  
  for dep in "${deps[@]}"; do
    if ! command -v "$dep" >/dev/null 2>&1; then
      missing_deps+=("$dep")
    fi
  done

  if [ ${#missing_deps[@]} -ne 0 ]; then
    echo -e "\nMissing dependencies: ${missing_deps[*]}"
    
    while [ $attempt -le $max_attempts ]; do
      read -rp "Do you want to install them now? [Y/n] " confirm
      
      # Validate input
      if ! validate_confirm "$confirm"; then
        echo "Invalid input. Please enter 'y', 'yes', 'n', or 'no'."
        ((attempt++))
        continue
      fi
      
      confirm="${confirm,,}"  # to lowercase

      if [[ "$confirm" =~ ^(y|yes)$ ]]; then
        echo -e "\nInstalling missing packages..."
        if sudo apt update; then
          if sudo apt install -y "${missing_deps[@]}"; then
            echo -e "\nDependencies installed successfully. Re-running checks..."
            exec bash "$0"
          else
            log_error "Failed to install some packages. Please check your internet connection and try again."
            ((attempt++))
          fi
        else
          log_error "Failed to update package list. Please check your internet connection."
          ((attempt++))
        fi
      elif [[ "$confirm" =~ ^(n|no)$ ]]; then
        echo -e "\nPlease install the missing packages manually and re-run the installer."
        exit 1
      fi
    done
    
    echo "Maximum installation attempts reached. Exiting."
    exit 1
  fi

  echo "All basic dependencies are installed"
  return 0
}


check_disk_space() {
    local required_space=5000000  # 5GB in KB
    local available_space
    
    # Validate df output
    available_space=$(df -k . 2>/dev/null | awk 'NR==2 {print $4}')
    
    if [[ -z "$available_space" ]] || ! [[ "$available_space" =~ ^[0-9]+$ ]]; then
        echo "Error: Unable to determine available disk space"
        return 1
    fi

    echo -e "\nChecking available disk space..."
    if [ "$available_space" -lt "$required_space" ]; then
        echo "Error: Insufficient disk space. Required: 5GB, Available: $(($available_space/1024/1024))GB"
        return 1
    fi
    echo "Sufficient disk space available ($(($available_space/1024/1024))GB)"
    return 0
}

check_memory() {
    local required_memory=2000000  # 2GB in KB
    local available_memory
    
    # Validate free output
    available_memory=$(free -k 2>/dev/null | awk '/Mem:/ {print $2}')
    
    if [[ -z "$available_memory" ]] || ! [[ "$available_memory" =~ ^[0-9]+$ ]]; then
        echo "Warning: Unable to determine available memory"
        return 0
    fi

    echo -e "\nChecking system memory..."
    if [ "$available_memory" -lt "$required_memory" ]; then
        echo "Warning: Low memory. Recommended: 2GB, Available: $(($available_memory/1024/1024))GB"
    else
        echo "Sufficient memory available ($(($available_memory/1024/1024))GB)"
    fi
}

# Main execution
check_os
check_dependencies || exit 1
check_disk_space || exit 1
check_memory

echo -e "\n=== Pre-installation checks completed successfully ==="
