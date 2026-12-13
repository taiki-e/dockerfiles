#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
set -CeEuo pipefail
IFS=$'\n\t'
trap -- 's=$?; printf >&2 "%s\n" "${0##*/}:${LINENO}: \`${BASH_COMMAND}\` exit with ${s}"; exit ${s}' ERR
cd -- "$(dirname -- "$0")"/..

# USAGE:
#    ./valgrind/build-docker.sh <ARCH> [DOCKER_BUILD_OPTIONS]

if [[ $# -lt 1 ]]; then
  cat <<EOF
USAGE:
    $0 <ARCH> [DOCKER_BUILD_OPTIONS]
EOF
  exit 1
fi
arch="$1"
shift
package=$(basename -- "$(cd -- "$(dirname -- "$0")" && pwd)")

# shellcheck source-path=SCRIPTDIR/..
. ./tools/build-docker-shared.sh

# https://valgrind.org/docs/manual/dist.news.html
valgrind_version=3.28.1
valgrind_latest=3.28.1
if [[ "${arch}" == "loong64" ]]; then
  # https://bugs.kde.org/show_bug.cgi?id=457504
  valgrind_version=3.27.0.GIT
  valgrind_latest="${valgrind_version}"
  valgrind_ref=415193296260ac5d40e097f8d58a91c7d918b23d
else
  valgrind_ref="${valgrind_version}"
  if [[ "${valgrind_ref}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    valgrind_ref="VALGRIND_${valgrind_ref//\./_}"
  fi
fi

build() {
  local target="$1"
  shift
  local build_args=()
  local platform
  case "${target}" in
    dist)
      platform=linux/amd64
      build_args+=(--target "${target}")
      ;;
    *)
      target="${env}"
      case "${arch}" in
        amd64 | i386) platform=linux/amd64 ;;
        armhf)
          case "${env}" in
            cross)
              platform=linux/arm/v7
              build_args+=(--build-arg RUNTIME_IMAGE=armhf-cross)
              ;;
            *) platform=linux/arm64/v8 ;;
          esac
          ;;
        arm64) platform=linux/arm64/v8 ;;
        loong64) platform=linux/loong64 ;;
        mips64el) platform=linux/mips64le ;;
        ppc64el) platform=linux/ppc64le ;;
        riscv64) platform=linux/riscv64 ;;
        s390x) platform=linux/s390x ;;
        *) bail "unrecognized dpkg arch '${arch}'" ;;
      esac
      ;;
  esac
  local dockerfile="${package}/Dockerfile"
  local full_tag="${repository}:${valgrind_version}-${arch}${target:+"-${target}"}"
  labels=(
    "${common_labels[@]}"
    "org.opencontainers.image.version=${valgrind_version}"
  )
  case "${arch}" in
    loong64)
      # https://github.com/loong64/docker-library/pkgs/container/debian
      build_args+=(
        --build-arg BUILD_IMAGE=debian:13
        --build-arg RUNTIME_IMAGE=ghcr.io/loong64/debian:forky-20261203@sha256:346466e38edfefb456cdd2349ce0eb23898b4adfffb58c3e99f35d8659b892b4
      )
      ;;
    mips64el)
      # Recent debian:12 images no longer include linux/mips64le.
      build_args+=(
        --build-arg BUILD_IMAGE=debian:12
        --build-arg RUNTIME_IMAGE=debian:bookworm-20260713@sha256:9344f8b8992482f80cba753f323adeaf17690076c095ccff6cc9536be98185dc
      )
      ;;
  esac
  build_args+=(
    --file "${dockerfile}" "${package}/"
    --platform "${platform}"
    --tag "${full_tag}"
    --build-arg "ARCH=${arch}"
    --build-arg "ENV=${env}"
    --build-arg "VALGRIND_REF=${valgrind_ref}"
  )
  if [[ "${valgrind_version}" == "${valgrind_latest}" ]]; then
    build_args+=(
      --tag "${repository}:${arch}${target:+"-${target}"}"
    )
  fi
  case "${arch}" in
    mips64el | ppc64el)
      local alias_arch="${arch%el}le"
      build_args+=(
        --tag "${repository}:${valgrind_version}-${alias_arch}${target:+"-${target}"}"
      )
      if [[ "${valgrind_version}" == "${valgrind_latest}" ]]; then
        build_args+=(
          --tag "${repository}:${alias_arch}${target:+"-${target}"}"
        )
      fi
      ;;
  esac
  build_args+=("$@")

  docker_buildx_build "${full_tag}" "${build_args[@]}"
}

log_dir="tmp/log/${package}/${valgrind_version}"
log_file="${log_dir}/build-docker-${arch}-${time}.log"
mkdir -p -- "${log_dir}"
case "${arch}" in
  amd64 | arm64 | armhf | i386) env='' ;;
  loong64 | mips64el | ppc64el | riscv64 | s390x) env=cross ;;
  *) bail "unrecognized arch '${arch}'" ;;
esac
printf 'info: build log will be saved at %s\n' "${log_file}"
build dist "$@" 2>&1 | tee -- "${log_file}"
build - "$@" 2>&1 | tee -a -- "${log_file}"
if [[ "${arch}" == "armhf" ]]; then
  env=cross build - "$@" 2>&1 | tee -a -- "${log_file}"
fi

x docker images "${repository}"
