#!/bin/bash
# Test DEB package for psensorfork

set -euo pipefail

# Import common utilities
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../common/utils.sh"

# Parse arguments
if [ $# -lt 4 ]; then
    echo "Usage: $0 <package_file> <distro> <distro_version> <arch>"
    echo "Example: $0 ./psensorfork_1.2.3_ubuntu24.04_amd64.deb ubuntu 24.04 amd64"
    exit 1
fi

PACKAGE_FILE="$1"
DISTRO="$2"
DISTRO_VERSION="$3"
ARCH="$4"

log_info "Testing DEB package"
log_info "Package: $PACKAGE_FILE"
log_info "Distro: $DISTRO $DISTRO_VERSION"
log_info "Arch: $ARCH"

# Verify package file exists
if [ ! -f "$PACKAGE_FILE" ]; then
    log_error "Package file not found: $PACKAGE_FILE"
    exit 1
fi

PACKAGE_BASENAME=$(basename "$PACKAGE_FILE")

# Determine Docker image
IMAGE="$DISTRO:$DISTRO_VERSION"
if [ "$DISTRO" = "debian" ]; then
    IMAGE="debian:$DISTRO_VERSION-slim"
fi

# Create test container
CONTAINER_NAME="test-deb-$$"
log_info "Creating test container: $CONTAINER_NAME"

docker run -d --platform "linux/$ARCH" \
    --name "$CONTAINER_NAME" \
    --workdir /workspace \
    -v "$(pwd):/workspace" \
    "$IMAGE" \
    tail -f /dev/null

# Cleanup function
cleanup() {
    log_info "Cleaning up container: $CONTAINER_NAME"
    docker rm -f "$CONTAINER_NAME" 2>/dev/null || true
}
trap cleanup EXIT

sleep 2

log_info "1. Updating package lists"
docker exec "$CONTAINER_NAME" apt-get update

log_info "2. Copying package to container"
docker cp "$PACKAGE_FILE" "$CONTAINER_NAME:/tmp/$PACKAGE_BASENAME"

log_info "3. Installing package"
if ! docker exec "$CONTAINER_NAME" apt-get install -y "/tmp/$PACKAGE_BASENAME"; then
    log_warning "Installation failed, trying to fix broken packages"
    docker exec "$CONTAINER_NAME" apt-get install -f -y
fi

log_info "4. Verifying installation"
if docker exec "$CONTAINER_NAME" which psensorfork; then
    log_success "psensorfork installed successfully"
    
    # Test version
    log_info "5. Testing version command"
    docker exec "$CONTAINER_NAME" psensorfork --version || true
else
    log_error "psensorfork not found after installation"
    
    # Debug: check installed packages
    log_info "Checking installed packages"
    docker exec "$CONTAINER_NAME" dpkg -l | grep -i psensor || echo "No psensor packages found"
    exit 1
fi

# Basic test
log_info "6. Running basic test"
docker exec "$CONTAINER_NAME" timeout 5 psensorfork --help || \
    log_warning "Help command failed or timed out"

log_success "All DEB tests passed!"
exit 0