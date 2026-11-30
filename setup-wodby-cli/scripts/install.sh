#!/usr/bin/env bash

set -euo pipefail

version="${INPUT_CLI_VERSION:-}"
expected_sha256="$(printf '%s' "${INPUT_CLI_SHA256:-}" | tr 'A-F' 'a-f')"
runner_os="${RUNNER_OS:-}"
runner_arch="${RUNNER_ARCH:-}"
install_dir="${WODBY_CLI_INSTALL_DIR:-/usr/local/bin}"

case "${runner_os}" in
  Linux)
    os="linux"
    ;;
  macOS)
    os="darwin"
    ;;
  Windows)
    echo "The Wodby CLI setup action does not currently support Windows runners" >&2
    exit 1
    ;;
  *)
    echo "Unsupported RUNNER_OS: ${runner_os}" >&2
    exit 1
    ;;
esac

case "${runner_arch}" in
  X64)
    arch="amd64"
    ;;
  ARM64)
    arch="arm64"
    ;;
  *)
    echo "Unsupported RUNNER_ARCH: ${runner_arch}" >&2
    exit 1
    ;;
esac

if [[ -n "${expected_sha256}" ]]; then
  # A checksum belongs to one archive of one release, so it only makes sense together with an exact version.
  if [[ -z "${version}" ]]; then
    echo "cli-sha256 requires cli-version: a checksum identifies one release" >&2
    exit 1
  fi
  if [[ ! "${expected_sha256}" =~ ^[0-9a-f]{64}$ ]]; then
    echo "cli-sha256 must be the 64 hexadecimal characters of a SHA-256 checksum" >&2
    exit 1
  fi
fi

release_path="latest/download"
if [[ -n "${version}" ]]; then
  release_path="download/${version#v}"
fi

cli_url="https://github.com/wodby/wodby-cli/releases/${release_path}/wodby-${os}-${arch}.tar.gz"
tar_command=(tar xz -C "${install_dir}")
if [[ ! -w "${install_dir}" ]]; then
  if ! command -v sudo >/dev/null 2>&1; then
    echo "Wodby CLI install directory is not writable and sudo is unavailable: ${install_dir}" >&2
    exit 1
  fi
  tar_command=(sudo "${tar_command[@]}")
fi

# The archive is saved before anything is extracted, so a download that fails halfway or does not match the expected
# checksum leaves nothing installed.
download_dir="$(mktemp -d)"
trap 'rm -rf "${download_dir}"' EXIT
archive="${download_dir}/wodby.tar.gz"

echo "Installing Wodby CLI from ${cli_url}"
curl -fsSL "${cli_url}" > "${archive}"

if [[ -n "${expected_sha256}" ]]; then
  if command -v sha256sum >/dev/null 2>&1; then
    actual_sha256="$(sha256sum "${archive}" | cut -d ' ' -f 1)"
  elif command -v shasum >/dev/null 2>&1; then
    actual_sha256="$(shasum -a 256 "${archive}" | cut -d ' ' -f 1)"
  else
    echo "Cannot verify cli-sha256: neither sha256sum nor shasum is available on this runner" >&2
    exit 1
  fi
  if [[ "${actual_sha256}" != "${expected_sha256}" ]]; then
    echo "The Wodby CLI archive does not match cli-sha256; nothing was installed" >&2
    echo "  expected: ${expected_sha256}" >&2
    echo "  actual:   ${actual_sha256}" >&2
    exit 1
  fi
  echo "Verified the SHA-256 checksum of the Wodby CLI archive"
fi

"${tar_command[@]}" < "${archive}"

if ! command -v wodby >/dev/null 2>&1; then
  echo "Wodby CLI was not found on PATH after extracting the GitHub release" >&2
  exit 1
fi

wodby version
