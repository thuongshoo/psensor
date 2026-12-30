#!/bin/bash
# Version calculation logic for CI/CD

set -euo pipefail

# Calculate version from git tag or workflow event
# Returns version string (e.g., "1.2.3" or "0.0.0-dev+abc123")
calculate_version() {
    local version=""
    local version_source=""
    
    if [[ "${GITHUB_EVENT_NAME:-}" == "push" && "${GITHUB_REF:-}" == refs/tags/* ]]; then
        # Case 1: Push with tag v*
        version="${GITHUB_REF#refs/tags/v}"
        version_source="tag"
        echo "🎯 Using version from tag: $version" >&2
        
    elif [[ "${GITHUB_EVENT_NAME:-}" == "workflow_dispatch" && "${USE_DEV_VERSION:-}" == "true" ]]; then
        # Case 2: Manual trigger with dev version
        local short_sha=$(git rev-parse --short HEAD)
        version="0.0.0-dev+$short_sha"
        version_source="dev"
        echo "🔧 Using dev version from commit: $version" >&2
        
    else
        # Case 3: Manual trigger without dev version - auto-increment
        local latest_tag=$(git describe --tags --abbrev=0 2>/dev/null || echo "v0.0.0")
        local tag_version="${latest_tag#v}"
        
        # Parse and increment patch version
        IFS='.' read -r major minor patch <<< "$tag_version"
        patch=$((patch + 1))
        version="$major.$minor.$patch-dev"
        version_source="auto"
        echo "⚡ Auto-incremented version: $version (from last tag: $latest_tag)" >&2
    fi
    
    # Output for workflow
    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
        echo "version=$version" >> "$GITHUB_OUTPUT"
        echo "version_source=$version_source" >> "$GITHUB_OUTPUT"
    else
        echo "$version"
    fi
}

# Get version for export
get_version() {
    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
        calculate_version
    else
        calculate_version
        # Return the version string
        calculate_version
    fi
}

# Export functions
export -f calculate_version
export -f get_version