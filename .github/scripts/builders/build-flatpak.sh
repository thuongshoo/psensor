#!/bin/bash
# Build Flatpak bundle for psensorfork

set -euo pipefail

# Import common utilities
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../common/utils.sh"
source "$SCRIPT_DIR/../common/version.sh"

# Parse arguments
if [ $# -lt 2 ]; then
    echo "Usage: $0 <arch> <version> [output_dir]"
    echo "Example: $0 amd64 1.2.3 ./artifacts"
    exit 1
fi

ARCH="$1"
VERSION="$2"
OUTPUT_DIR="${3:-./artifacts}"

log_info "Building Flatpak bundle: $ARCH v$VERSION"
log_info "Output directory: $OUTPUT_DIR"

# Create output directory
mkdir -p "$OUTPUT_DIR"

# Determine Docker image with flatpak-builder
IMAGE="ubuntu:24.04"

log_info "Docker image: $IMAGE"
log_info "Platform: linux/$ARCH"

# Create inline Docker build script
DOCKER_SCRIPT=$(cat << 'DOCKER_EOF'
#!/bin/bash
set -ex

echo "=== INSIDE CONTAINER: FLATPAK BUILD ==="
echo "Architecture: $1"
echo "PWD: $(pwd)"
echo "Home: $HOME"

# 1. Install flatpak-builder and dependencies
echo "--- Updating apt ---"
apt-get -o Acquire::Retries=5 -o Acquire::http::Timeout=30  update

echo "--- Installing flatpak-builder ---"
apt-get -o Acquire::Retries=5 -o Acquire::http::Timeout=30  install -y flatpak-builder flatpak

# 2. Add flathub remote
echo "--- Adding flathub remote ---"
flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo

# 3. Install GNOME runtime (needed for build)
echo "--- Installing GNOME runtime ---"
flatpak -o Acquire::Retries=5 -o Acquire::http::Timeout=30  install -y flathub org.gnome.Platform//50 org.gnome.Sdk//50

# 4. Build flatpak
echo "--- Building flatpak ---"
flatpak-builder --keep-build-dirs --repo=repo build-dir \
    com.github.thuongshoo.psensorfork.yml \
    --force-clean --disable-updates

# 5. Create bundle
echo "--- Creating .flatpak bundle ---"
flatpak build-bundle repo psensorfork.flatpak com.github.thuongshoo.psensorfork

# 6. Copy to workspace
echo "--- Copying bundle to workspace ---"
cp psensorfork.flatpak /workspace/
echo "FLATPAK_READY:psensorfork.flatpak"

echo "=== CONTAINER DONE ==="
DOCKER_EOF
)

# Write Docker script to temp file
DOCKER_SCRIPT_FILE="/tmp/docker-build-flatpak-$$.sh"
echo "$DOCKER_SCRIPT" > "$DOCKER_SCRIPT_FILE"
chmod +x "$DOCKER_SCRIPT_FILE"

# Run Docker build
log_info "Running Docker build..."
docker run --platform "linux/$ARCH" --rm \
    -v "$(pwd):/workspace" \
    -v "$DOCKER_SCRIPT_FILE:/docker-build.sh" \
    -w "/workspace" \
    "$IMAGE" \
    /docker-build.sh "$ARCH" 2>&1 | tee /tmp/docker-build-flatpak-$$.log

DOCKER_EXIT=$?
log_info "Docker exit code: $DOCKER_EXIT"

# Cleanup temp script
rm -f "$DOCKER_SCRIPT_FILE"

if [ $DOCKER_EXIT -ne 0 ]; then
    log_error "Docker build failed!"
    log_error "Last 50 lines of output:"
    tail -50 /tmp/docker-build-flatpak-$$.log
    rm -f /tmp/docker-build-flatpak-$$.log
    exit 1
fi

# Extract bundle name from output
BUNDLE_LINE=$(grep "FLATPAK_READY:" /tmp/docker-build-flatpak-$$.log | tail -1)

if [ -z "$BUNDLE_LINE" ]; then
    log_error "No FLATPAK_READY line in output"
    log_error "Full output:"
    cat /tmp/docker-build-flatpak-$$.log
    rm -f /tmp/docker-build-flatpak-$$.log
    exit 1
fi

BUNDLE_NAME=$(echo "$BUNDLE_LINE" | cut -d: -f2- | tr -d '[:space:]')
log_info "Bundle from container: '$BUNDLE_NAME'"

# Verify bundle file exists
if [ ! -f "$BUNDLE_NAME" ]; then
    log_error "Bundle file not found: $BUNDLE_NAME"
    log_error "Files in workspace:"
    ls -la
    rm -f /tmp/docker-build-flatpak-$$.log
    exit 1
fi

# Rename bundle
NEW_NAME="psensorfork_${VERSION}_flatpak_${ARCH}.flatpak"
mv "$BUNDLE_NAME" "$NEW_NAME"

# Move to output directory
if [ "$OUTPUT_DIR" != "." ]; then
    mkdir -p "$OUTPUT_DIR"
    mv "$NEW_NAME" "$OUTPUT_DIR/"
    FINAL_PATH="$OUTPUT_DIR/$NEW_NAME"
else
    FINAL_PATH="$NEW_NAME"
fi

log_success "FINAL BUNDLE: $FINAL_PATH"
rm -f /tmp/docker-build-flatpak-$$.log

# Output for workflow
echo "$FINAL_PATH"