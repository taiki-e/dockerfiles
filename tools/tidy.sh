#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
set -CeEuo pipefail
IFS=$'\n\t'
trap -- 'printf >&2 "%s\n" "${0##*/}: trapped SIGINT"; exit 1' SIGINT
CDPATH='' cd -P -- "$(dirname -- "$0")"/..

# USAGE:
#    GITHUB_TOKEN=$(gh auth token) ./tools/tidy.sh
#
# Note: This script requires the following tools:
# - docker or podman (or compatible CLI specified by TIDY_DOCKER_PATH. when both available and TIDY_DOCKER_PATH is not set, docker is preferred)
#
# This script is shared by projects under github.com/taiki-e, so there may also
# be checks for files not included in this repository, but they will be skipped
# if the corresponding files do not exist.
# It is not intended for manual editing.

bail() {
  if [[ -n "${GITHUB_ACTIONS:-}" ]]; then
    printf '::error::%s\n' "$*"
  else
    printf >&2 'error: %s\n' "$*"
  fi
  exit 1
}

if [[ $# -gt 0 ]]; then
  cat <<EOF
USAGE:
    $0
EOF
  exit 1
fi

image='ghcr.io/taiki-e/tidy'
if [[ -n "${TIDY_DEV:-}" ]]; then
  image+=':latest'
else
  IFS= LC_ALL=C read -r tag <./tools/.tidy/Dockerfile
  if { [[ "${tag}" == "FROM ${image}:"* ]] || [[ "${tag}" == "FROM ${image}@sha256:"* ]]; } && [[ "${tag#FROM }" =~ [\ \r\t\v\f\\] ]]; then
    image="${tag#FROM }"
  else
    bail "unexpected version dockerfile"
  fi
fi
user="$(id -u):$(id -g)"
workdir="${PWD}"
tmp=$(mktemp -d)
trap -- 'rm -rf -- "${tmp:?}"' EXIT
mkdir -p -- "${tmp}"/{pwsh-cache,pwsh-local,zizmor-cache,dummy-dir,tmp}
printf '' >"${tmp}"/dummy
code=0
color=''
if [[ -t 1 ]] || [[ -n "${GITHUB_ACTIONS:-}" ]]; then
  color=1
fi
# Refs:
# - https://docs.docker.com/reference/cli/docker/container/run/
# - https://docs.podman.io/en/latest/markdown/podman-run.1.html
# - https://cheatsheetseries.owasp.org/cheatsheets/Docker_Security_Cheat_Sheet.html
common_args=(
  run --rm --init
  --cap-drop=all
  --security-opt=no-new-privileges
  --read-only
  --env GITHUB_ACTIONS
  --env CI
  --env CARGO_TERM_COLOR
  --env REMOVE_UNUSED_WORDS
  --env TIDY_COLOR_ALWAYS="${color}"
  --env TIDY_CALLER="$0"
  --env TIDY_EXPECTED_MARKDOWN_FILE_COUNT
  --env TIDY_EXPECTED_RUST_FILE_COUNT
  --env TIDY_EXPECTED_CLANG_FORMAT_FILE_COUNT
  --env TIDY_EXPECTED_PRETTIER_FILE_COUNT
  --env TIDY_EXPECTED_TOML_FILE_COUNT
  --env TIDY_EXPECTED_SHELL_FILE_COUNT
  --env TIDY_EXPECTED_DOCKER_FILE_COUNT
)
if [[ -n "${TIDY_DOCKER_PATH:-}" ]]; then
  docker="${TIDY_DOCKER_PATH}"
elif type -P docker >/dev/null; then
  docker='docker'
elif type -P podman >/dev/null; then
  docker='podman'
else
  bail 'this script requires docker or podman'
fi
rootless=''
if [[ "$("${docker}" --version)" == *'podman'* ]]; then
  if [[ "$("${docker}" info)" == *'rootless: true'* ]]; then
    rootless=1
  fi
elif [[ "$("${docker}" info -f '{{println .SecurityOptions}}')" == *'rootless'* ]]; then
  rootless=1
fi
if [[ -n "${rootless}" ]]; then
  printf 'docker path: %s\n' "${docker} (rootless)"
else
  printf 'docker path: %s\n' "${docker}"
  common_args+=(--user "${user}")
fi

bind_mount() {
  local source="$1" target="$2"
  case "${source}${target}" in
    *[,\"$'\r\n']*) printf -- '--mount=type=bind,"source=%s","target=%s"%s' "${source//\"/\"\"}" "${target//\"/\"\"}" "${3:+,${3}}" ;;
    *) printf -- '--mount=type=bind,source=%s,target=%s%s' "${source}" "${target}" "${3:+,${3}}" ;;
  esac
}

# Map ignored files (e.g., .env) to dummy files.
git status --porcelain=v1 --ignored --untracked-files=normal --no-renames -z >"${tmp}/status"
while IFS= read -r -d '' entry; do
  [[ "${entry}" == '!! '* ]] || continue
  path=${entry#'!! '}
  if [[ -d "${path}" ]]; then
    source="${tmp}/dummy-dir"
  else
    source="${tmp}/dummy"
  fi
  common_args+=("$(bind_mount "${source}" "${workdir}/${path}" ro)")
done <"${tmp}/status"

docker_run() {
  local script="$1"
  shift
  "${docker}" "${common_args[@]}" "$@" "${image}" /checks/"${script}"
  code2="$?"
  if [[ ${code} -eq 0 ]] && [[ ${code2} -ne 0 ]]; then
    code="${code2}"
  fi
}

set +e
docker_run offline.sh \
  "$(bind_mount "${workdir}" "${workdir}")" --workdir "${workdir}" \
  "$(bind_mount "${workdir}/.git" "${workdir}/.git" ro)" \
  "$(bind_mount "${tmp}/tmp" /tmp/tidy)" \
  "$(bind_mount "${tmp}/pwsh-cache" /.cache/powershell)" \
  "$(bind_mount "${tmp}/pwsh-local" /.local/share/powershell)" \
  --network=none
# Some good audits requires access to GitHub API.
docker_run zizmor.sh \
  "$(bind_mount "${workdir}" "${workdir}" ro)" --workdir "${workdir}" \
  "$(bind_mount "${tmp}/zizmor-cache" /.cache/zizmor)" \
  --env GH_TOKEN --env GITHUB_TOKEN --env ZIZMOR_GITHUB_TOKEN
# We use remote dictionary.
docker_run cspell.sh \
  "$(bind_mount "${workdir}" "${workdir}" ro)" --workdir "${workdir}" \
  "$(bind_mount "${workdir}/.github/.cspell/project-dictionary.txt" "${workdir}/.github/.cspell/project-dictionary.txt")" \
  "$(bind_mount "${workdir}/.github/.cspell/rust-dependencies.txt" "${workdir}/.github/.cspell/rust-dependencies.txt")" \
  "$(bind_mount "${tmp}/tmp" /tmp/tidy)"

exit "${code}"
