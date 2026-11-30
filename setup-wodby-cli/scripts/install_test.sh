#!/usr/bin/env bash

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "${tmp_dir}"' EXIT

mock_dir="${tmp_dir}/mock"
install_dir="${tmp_dir}/bin"
payload_dir="${tmp_dir}/payload"
archive="${tmp_dir}/wodby.tar.gz"
url_file="${tmp_dir}/url"
mkdir -p "${mock_dir}" "${install_dir}" "${payload_dir}"

cat > "${payload_dir}/wodby" <<'EOF'
#!/usr/bin/env bash
echo "Wodby CLI version test"
EOF
chmod +x "${payload_dir}/wodby"
tar czf "${archive}" -C "${payload_dir}" wodby

cat > "${mock_dir}/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
url="${!#}"
printf '%s\n' "${url}" > "${WODBY_TEST_URL_FILE}"
cat "${WODBY_TEST_ARCHIVE}"
EOF
chmod +x "${mock_dir}/curl"

run_case() {
  local runner_os="$1"
  local runner_arch="$2"
  local version="$3"
  local expected_url="$4"

  rm -f "${install_dir}/wodby" "${url_file}"
  PATH="${mock_dir}:${install_dir}:${PATH}" \
    RUNNER_OS="${runner_os}" \
    RUNNER_ARCH="${runner_arch}" \
    INPUT_CLI_VERSION="${version}" \
    WODBY_CLI_INSTALL_DIR="${install_dir}" \
    WODBY_TEST_ARCHIVE="${archive}" \
    WODBY_TEST_URL_FILE="${url_file}" \
    "${script_dir}/install.sh" >/dev/null

  if [[ "$(<"${url_file}")" != "${expected_url}" ]]; then
    echo "Unexpected CLI URL for ${runner_os}/${runner_arch}: $(<"${url_file}")" >&2
    exit 1
  fi
}

run_case \
  Linux \
  X64 \
  "" \
  "https://github.com/wodby/wodby-cli/releases/latest/download/wodby-linux-amd64.tar.gz"

run_case \
  macOS \
  ARM64 \
  v2.8.0 \
  "https://github.com/wodby/wodby-cli/releases/download/2.8.0/wodby-darwin-arm64.tar.gz"

if command -v sha256sum >/dev/null 2>&1; then
  archive_sha256="$(sha256sum "${archive}" | cut -d ' ' -f 1)"
else
  archive_sha256="$(shasum -a 256 "${archive}" | cut -d ' ' -f 1)"
fi

# Runs the installer with a checksum and reports whether it succeeded, keeping its messages for the caller.
run_checksum_case() {
  local version="$1"
  local checksum="$2"

  rm -f "${install_dir}/wodby" "${url_file}"
  PATH="${mock_dir}:${install_dir}:${PATH}" \
    RUNNER_OS=Linux \
    RUNNER_ARCH=X64 \
    INPUT_CLI_VERSION="${version}" \
    INPUT_CLI_SHA256="${checksum}" \
    WODBY_CLI_INSTALL_DIR="${install_dir}" \
    WODBY_TEST_ARCHIVE="${archive}" \
    WODBY_TEST_URL_FILE="${url_file}" \
    "${script_dir}/install.sh" >"${tmp_dir}/output" 2>&1
}

expect_refused() {
  local name="$1"
  local message="$2"

  if [[ -e "${install_dir}/wodby" ]]; then
    echo "${name}: the CLI was installed although the installer had to refuse" >&2
    exit 1
  fi
  if ! grep -q "${message}" "${tmp_dir}/output"; then
    echo "${name}: expected a message containing '${message}', got:" >&2
    cat "${tmp_dir}/output" >&2
    exit 1
  fi
}

if ! run_checksum_case 2.8.0 "${archive_sha256}" || [[ ! -x "${install_dir}/wodby" ]]; then
  echo "A matching checksum did not install the CLI:" >&2
  cat "${tmp_dir}/output" >&2
  exit 1
fi

if ! run_checksum_case 2.8.0 "$(printf '%s' "${archive_sha256}" | tr 'a-f' 'A-F')" || [[ ! -x "${install_dir}/wodby" ]]; then
  echo "A matching checksum in upper case did not install the CLI:" >&2
  cat "${tmp_dir}/output" >&2
  exit 1
fi

wrong_sha256="$(printf '%064d' 0)"
if run_checksum_case 2.8.0 "${wrong_sha256}"; then
  echo "A checksum that does not match was accepted" >&2
  exit 1
fi
expect_refused "wrong checksum" "does not match cli-sha256"

if run_checksum_case "" "${archive_sha256}"; then
  echo "A checksum without a version was accepted" >&2
  exit 1
fi
expect_refused "checksum without version" "cli-sha256 requires cli-version"
if [[ -e "${url_file}" ]]; then
  echo "A checksum without a version still downloaded the CLI" >&2
  exit 1
fi

if run_checksum_case 2.8.0 "not-a-checksum"; then
  echo "A malformed checksum was accepted" >&2
  exit 1
fi
expect_refused "malformed checksum" "64 hexadecimal characters"

echo "Wodby CLI installer tests passed"
