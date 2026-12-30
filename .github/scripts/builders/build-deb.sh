#!/bin/bash
# Build DEB package for psensorfork

set -euo pipefail

# Import common utilities
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../common/utils.sh"
source "$SCRIPT_DIR/../common/version.sh"

# Parse arguments
if [ $# -lt 4 ]; then
    echo "Usage: $0 <distro> <distro_version> <arch> <version> [output_dir]"
    echo "Example: $0 ubuntu 24.04 amd64 1.2.3 ./artifacts"
    exit 1
fi

DISTRO="$1"
DISTRO_VERSION="$2"
ARCH="$3"
VERSION="$4"
OUTPUT_DIR="${5:-./artifacts}"

log_info "Building DEB package: $DISTRO $DISTRO_VERSION ($ARCH) v$VERSION"
log_info "Output directory: $OUTPUT_DIR"

# Create output directory
mkdir -p "$OUTPUT_DIR"

# Determine Docker image
IMAGE="$DISTRO:$DISTRO_VERSION"
if [ "$DISTRO" = "debian" ]; then
    IMAGE="debian:$DISTRO_VERSION-slim"
fi

log_info "Docker image: $IMAGE"
log_info "Platform: linux/$ARCH"

# Create inline Docker build script
DOCKER_SCRIPT=$(cat << 'DOCKER_EOF'
#!/bin/bash
set -ex

echo "=== INSIDE CONTAINER ==="
echo "Distro: $1"
echo "PWD: $(pwd)"
echo "Home: $HOME"

# 1. Install dependencies
echo "--- Updating apt ---"
apt-get update

echo "--- Installing appindicator ---"
if [ "$1" = "ubuntu" ]; then
    apt-get install -y libappindicator3-dev
elif [ "$1" = "debian" ]; then
    apt-get install -y libayatana-appindicator3-dev
else
    echo "ERROR: Unknown distro: $1"
    exit 1
fi

echo "--- Installing other deps ---"
apt-get install -y \
    devscripts \
    debhelper \
    build-essential \
    cmake \
    pkg-config \
    gettext \
    help2man \
    libatasmart-dev \
    libcairo2-dev \
    libcurl4-openssl-dev \
    libglib2.0-dev \
    libgtk-3-dev \
    libgtop2-dev \
    libjson-c-dev \
    libmicrohttpd-dev \
    libnotify-dev \
    libsensors-dev \
    libudisks2-dev \
    libx11-dev \
    libxnvctrl-dev \
    libunity-dev \
    asciidoc bison flex

# 2. Build package
echo "--- Building package ---"

if [ -f ./debian ]; then
    rm -rf debian
fi
cp -rv debian_data debian

echo "Checking debian directory..."
ls -la debian/ 2>/dev/null || echo "No debian directory yet"

echo "Running dpkg-buildpackage..."
dpkg-buildpackage -us -uc -b --no-sign

# 3. Find and copy package
echo "--- Finding package ---"
PKG_PATH=$(find .. -maxdepth 1 -name "psensorfork_*.deb" -type f | head -1)

if [ -z "$PKG_PATH" ]; then
    echo "ERROR: No package found!"
    echo "Searching everywhere..."
    find / -name "*.deb" -type f 2>/dev/null | head -10
    exit 1
fi

echo "Found package: $PKG_PATH"
cp "$PKG_PATH" /workspace/
echo "PACKAGE_READY:$(basename "$PKG_PATH")"

echo "=== CONTAINER DONE ==="
DOCKER_EOF
)

# Write Docker script to temp file
DOCKER_SCRIPT_FILE="/tmp/docker-build-deb-$$.sh"
echo "$DOCKER_SCRIPT" > "$DOCKER_SCRIPT_FILE"
chmod +x "$DOCKER_SCRIPT_FILE"

# Run Docker build
log_info "Running Docker build..."
docker run --platform "linux/$ARCH" --rm \
    -v "$(pwd):/workspace" \
    -v "$DOCKER_SCRIPT_FILE:/docker-build.sh" \
    -w "/workspace" \
    "$IMAGE" \
    /docker-build.sh "$DISTRO" 2>&1 | tee /tmp/docker-build-deb-$$.log

DOCKER_EXIT=$?
log_info "Docker exit code: $DOCKER_EXIT"

# Cleanup temp script
rm -f "$DOCKER_SCRIPT_FILE"

if [ $DOCKER_EXIT -ne 0 ]; then
    log_error "Docker build failed!"
    log_error "Last 50 lines of output:"
    tail -50 /tmp/docker-build-deb-$$.log
    rm -f /tmp/docker-build-deb-$$.log
    exit 1
fi

# Extract package name from output
PACKAGE_LINE=$(grep "PACKAGE_READY:" /tmp/docker-build-deb-$$.log | tail -1)

if [ -z "$PACKAGE_LINE" ]; then
    log_error "No PACKAGE_READY line in output"
    log_error "Full output:"
    cat /tmp/docker-build-deb-$$.log
    rm -f /tmp/docker-build-deb-$$.log
    exit 1
fi

PACKAGE_NAME=$(echo "$PACKAGE_LINE" | cut -d: -f2- | tr -d '[:space:]')
log_info "Package from container: '$PACKAGE_NAME'"

# Verify package file exists
if [ ! -f "$PACKAGE_NAME" ]; then
    log_error "Package file not found: $PACKAGE_NAME"
    log_error "Files in workspace:"
    ls -la
    rm -f /tmp/docker-build-deb-$$.log
    exit 1
fi

# Rename package
NEW_NAME="psensorfork_${VERSION}_${DISTRO}${DISTRO_VERSION}_${ARCH}.deb"
mv "$PACKAGE_NAME" "$NEW_NAME"

# Move to output directory
if [ "$OUTPUT_DIR" != "." ]; then
    mkdir -p "$OUTPUT_DIR"
    mv "$NEW_NAME" "$OUTPUT_DIR/"
    FINAL_PATH="$OUTPUT_DIR/$NEW_NAME"
else
    FINAL_PATH="$NEW_NAME"
fi

log_success "FINAL PACKAGE: $FINAL_PATH"
rm -f /tmp/docker-build-deb-$$.log

# Output for workflow
echo "$FINAL_PATH"