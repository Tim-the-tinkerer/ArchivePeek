#!/bin/bash
# Download and bundle the official 7-Zip macOS console binary into the app.
set -euo pipefail

cd "$(dirname "$0")"

APP="${1:-ArchivePeek.app}"
TOOLS_DIR="${APP}/Contents/Resources/Tools"

# Pinned to the official 7-Zip 26.06 macOS release.
# 26.06 publishes arm64 and x86_64 separately. They are joined into one universal 7zz.
SEVENZIP_VERSION="26.06"
SEVENZIP_RELEASE_TAG="26.06"
SEVENZIP_ARCHIVE="7z2606-mac.tar.xz"
SEVENZIP_SHA256="b6f17920b4240940461dac8ef4009891881ac44d2a5ead625ede2ec8472185dd"
SEVENZIP_ARCHIVE_X64="7z2606-mac-x64.tar.xz"
SEVENZIP_SHA256_X64="3af68b124052da7fc2a246c96b0bea6a68bfee389baa788f4cead1a133445586"

CACHE_ROOT=".cache/sevenzip-${SEVENZIP_VERSION}"
ARCHIVE_PATH="${CACHE_ROOT}/${SEVENZIP_ARCHIVE}"
ARCHIVE_X64_PATH="${CACHE_ROOT}/${SEVENZIP_ARCHIVE_X64}"
EXTRACT_DIR="${CACHE_ROOT}/extracted"
EXTRACT_X64_DIR="${CACHE_ROOT}/extracted-x64"

mkdir -p "${TOOLS_DIR}" "${CACHE_ROOT}"

verify_sha256() {
    local file="$1"
    local expected="$2"
    local actual
    actual="$(shasum -a 256 "${file}" | awk '{print $1}')"
    [[ "${actual}" == "${expected}" ]]
}

download_one() {
    local path="$1"
    local name="$2"
    local expected="$3"
    local url="https://github.com/ip7z/7zip/releases/download/${SEVENZIP_RELEASE_TAG}/${name}"

    if [[ -f "${path}" ]] && verify_sha256 "${path}" "${expected}"; then
        echo "  Using cached ${name}"
        return 0
    fi

    echo "  Downloading 7-Zip ${SEVENZIP_VERSION} (${name})..."
    rm -f "${path}"
    if ! curl -fsSL --retry 3 --retry-delay 2 -o "${path}" "${url}"; then
        echo "  Download failed." >&2
        rm -f "${path}"
        return 1
    fi

    if ! verify_sha256 "${path}" "${expected}"; then
        echo "  Error: SHA-256 mismatch for ${name}" >&2
        rm -f "${path}"
        return 1
    fi
}

download_sevenzip() {
    download_one "${ARCHIVE_PATH}" "${SEVENZIP_ARCHIVE}" "${SEVENZIP_SHA256}" \
        && download_one "${ARCHIVE_X64_PATH}" "${SEVENZIP_ARCHIVE_X64}" "${SEVENZIP_SHA256_X64}"
}

extract_sevenzip() {
    rm -rf "${EXTRACT_DIR}" "${EXTRACT_X64_DIR}"
    mkdir -p "${EXTRACT_DIR}" "${EXTRACT_X64_DIR}"
    tar -xJf "${ARCHIVE_PATH}" -C "${EXTRACT_DIR}"
    tar -xJf "${ARCHIVE_X64_PATH}" -C "${EXTRACT_X64_DIR}"
}

bundle_from_download() {
    local source_arm="${EXTRACT_DIR}/7zz"
    local source_x64="${EXTRACT_X64_DIR}/7zz"
    local source_license="${EXTRACT_DIR}/License.txt"
    local bundled="${TOOLS_DIR}/7zz"

    if [[ ! -x "${source_arm}" || ! -x "${source_x64}" ]]; then
        echo "  Error: 7zz not found in downloaded archives" >&2
        return 1
    fi

    lipo -create "${source_arm}" "${source_x64}" -output "${bundled}"
    chmod +x "${bundled}"
    xattr -cr "${bundled}" 2>/dev/null || true

    if ! lipo -info "${bundled}" | grep -q "arm64" || ! lipo -info "${bundled}" | grep -q "x86_64"; then
        echo "  Error: bundled 7zz is not a universal binary" >&2
        return 1
    fi

    if [[ -f "${source_license}" ]]; then
        cp "${source_license}" "${TOOLS_DIR}/7-Zip-LICENSE.txt"
        mkdir -p "ThirdParty"
        cp "${source_license}" "ThirdParty/7-Zip-LICENSE.txt"
    fi

    echo "  Bundled official 7zz ${SEVENZIP_VERSION} (universal arm64 + x86_64)"

    if ! "${TOOLS_DIR}/7zz" >/dev/null 2>&1; then
        echo "  Warning: bundled 7zz failed smoke test" >&2
    fi

    return 0
}

bundle_from_system_fallback() {
    echo "  Trying local system install as fallback..." >&2

    for candidate in \
        "/opt/homebrew/bin/7zz" \
        "/usr/local/bin/7zz" \
        "$(command -v 7zz 2>/dev/null || true)"; do
        if [[ -n "${candidate}" && -x "${candidate}" ]]; then
            cp "${candidate}" "${TOOLS_DIR}/7zz"
            chmod +x "${TOOLS_DIR}/7zz"
            if [[ -f "ThirdParty/7-Zip-LICENSE.txt" ]]; then
                cp "ThirdParty/7-Zip-LICENSE.txt" "${TOOLS_DIR}/7-Zip-LICENSE.txt"
            fi
            echo "  Bundled 7zz from ${candidate} (fallback)"
            return 0
        fi
    done

    return 1
}

echo "Vendoring archive tools into ${TOOLS_DIR}..."

if download_sevenzip && extract_sevenzip && bundle_from_download; then
    echo "Done."
    exit 0
fi

ALLOW_SYSTEM_FALLBACK="${ALLOW_SYSTEM_FALLBACK:-false}"
if [[ "${ALLOW_SYSTEM_FALLBACK}" == "true" ]] && bundle_from_system_fallback; then
    echo "Done (fallback)."
    exit 0
fi

echo "  Error: could not download or locate 7zz." >&2
echo "  Check your network connection." >&2
exit 1