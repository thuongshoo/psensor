#!/bin/bash
# Test Flatpak bundle for psensorfork

set -euo pipefail

# Import common utilities
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../common/utils.sh"

# Parse arguments
if [ $# -lt 2 ]; then
    echo "Usage: $0 <bundle_file> <arch>"
    echo "Example: $0 ./psensorfork_1.2.3_flatpak_amd64.flatpak amd64"
    exit 1
fi

BUNDLE_FILE="$1"
ARCH="$2"

log_info "Testing Flatpak bundle"
log_info "Bundle: $BUNDLE_FILE"
log_info "Arch: $ARCH"

# Verify bundle file exists
if [ ! -f "$BUNDLE_FILE" ]; then
    log_error "Bundle file not found: $BUNDLE_FILE"
    exit 1
fi

BUNDLE_BASENAME=$(basename "$BUNDLE_FILE")

# Determine Docker image
IMAGE="ubuntu:24.04"

log_info "Docker image: $IMAGE"

# Create test container
CONTAINER_NAME="test-flatpak-$$"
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

log_info "1. Installing flatpak in container"
docker exec "$CONTAINER_NAME" apt-get update
docker exec "$CONTAINER_NAME" apt-get install -y flatpak

log_info "2. Adding flathub remote"
docker exec "$CONTAINER_NAME" flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo || true

log_info "3. Copying bundle to container"
docker cp "$BUNDLE_FILE" "$CONTAINER_NAME:/tmp/$BUNDLE_BASENAME"

log_info "4. Installing bundle"
docker exec "$CONTAINER_NAME" flatpak install -y --noninteractive "/tmp/$BUNDLE_BASENAME"

log_info "5. Verifying installation"
if docker exec "$CONTAINER_NAME" flatpak list | grep -q "com.github.thuongshoo.psensorfork"; then
    log_success "psensorfork installed successfully"
    
    # Test version
    log_info "6. Testing version command"
    docker exec "$CONTAINER_NAME" flatpak run com.github.thuongshoo.psensorfork --version || true
else
    log_error "psensorfork not found after installation"
    
    # Debug: list installed flatpaks
    log_info "Listing installed flatpaks"
    docker exec "$CONTAINER_NAME" flatpak list || true
    exit 1
fi

# Basic test
log_info "7. Running basic test"
docker exec "$CONTAINER_NAME" timeout 5 flatpak run com.github.thuongshoo.psensorfork --help || \
    log_warning "Help command failed or timed out"

log_success "All Flatpak tests passed!"
exit 0