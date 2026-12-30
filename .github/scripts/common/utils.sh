#!/bin/bash
# Common utility functions for CI/CD scripts

set -euo pipefail

# ========== COLOR FUNCTIONS ==========
color_red() { echo -e "\033[31m$1\033[0m"; }
color_green() { echo -e "\033[32m$1\033[0m"; }
color_yellow() { echo -e "\033[33m$1\033[0m"; }
color_blue() { echo -e "\033[34m$1\033[0m"; }

# ========== LOGGING FUNCTIONS ==========
log_info() {
    color_blue "[INFO] $1"
}

log_success() {
    color_green "[SUCCESS] $1"
}

log_warning() {
    color_yellow "[WARNING] $1"
}

log_error() {
    color_red "[ERROR] $1"
}

# ========== VALIDATION FUNCTIONS ==========
validate_file_exists() {
    if [ ! -f "$1" ]; then
        log_error "File not found: $1"
        return 1
    fi
    log_info "File exists: $1"
}

validate_directory_exists() {
    if [ ! -d "$1" ]; then
        log_error "Directory not found: $1"
        return 1
    fi
    log_info "Directory exists: $1"
}

validate_command_exists() {
    if ! command -v "$1" >/dev/null 2>&1; then
        log_error "Command not found: $1"
        return 1
    fi
    log_info "Command available: $1"
}

# ========== DOCKER HELPER FUNCTIONS ==========
docker_run_with_cleanup() {
    local container_name="$1"
    local image="$2"
    shift 2
    local docker_args=("$@")
    
    # Run container
    docker run -d --name "$container_name" "${docker_args[@]}" "$image" tail -f /dev/null
    
    # Register cleanup
    trap "docker rm -f '$container_name' 2>/dev/null || true" EXIT
}

docker_exec_with_retry() {
    local container_name="$1"
    shift
    local max_retries=3
    local retry=0
    
    while [ $retry -lt $max_retries ]; do
        if docker exec "$container_name" "$@"; then
            return 0
        fi
        retry=$((retry + 1))
        if [ $retry -lt $max_retries ]; then
            log_warning "Command failed, retrying ($retry/$max_retries)..."
            sleep 2
        fi
    done
    
    log_error "Command failed after $max_retries retries"
    return 1
}

# ========== FILE OPERATIONS ==========
copy_to_output() {
    local src_file="$1"
    local output_dir="$2"
    
    mkdir -p "$output_dir"
    cp "$src_file" "$output_dir/"
    log_success "Copied to output: $output_dir"
}

find_package_file() {
    local search_dir="$1"
    local pattern="$2"
    
    find "$search_dir" -maxdepth 2 -name "$pattern" -type f | head -1
}

# ========== VERSION FUNCTIONS ==========
get_version_from_tag() {
    local ref="$1"
    if [[ "$ref" == refs/tags/* ]]; then
        echo "${ref#refs/tags/v}"
    else
        echo "0.0.0-dev"
    fi
}

# ========== EXPORT FUNCTIONS ==========
export -f color_red color_green color_yellow color_blue
export -f log_info log_success log_warning log_error
export -f validate_file_exists validate_directory_exists validate_command_exists
export -f docker_run_with_cleanup docker_exec_with_retry
export -f copy_to_output find_package_file
export -f get_version_from_tag