# syntax=docker/dockerfile:1
# SPDX-License-Identifier: Apache-2.0 OR MIT

ARG MODE
ARG DISTRO
ARG DISTRO_VERSION

# https://github.com/Kitware/CMake/releases
# TODO: update to 4
ARG CMAKE_VERSION=3.31.12
# https://apt.llvm.org
# TODO: update to 21
ARG LLVM_VERSION=15

FROM ghcr.io/taiki-e/downloader AS cmake
SHELL ["/bin/bash", "-CeEuxo", "pipefail", "-c"]
ARG CMAKE_VERSION
RUN <<EOF
dpkg_arch=$(dpkg --print-architecture)
case "${dpkg_arch##*-}" in
    amd64) cmake_arch=x86_64 ;;
    arm64) cmake_arch=aarch64 ;;
    *) printf >&2 'unsupported architecture %s\n' "'${dpkg_arch}'" && exit 1 ;;
esac
mkdir -p -- cmake
curl --proto '=https' --tlsv1.2 -fsSL --retry 10 --retry-all-errors "https://github.com/Kitware/CMake/releases/download/v${CMAKE_VERSION}/cmake-${CMAKE_VERSION}-linux-${cmake_arch}.tar.gz" \
    | tar xzf - --strip-components 1 -C /cmake
du -h -d1 /cmake
find /cmake/doc -depth -type f ! -name Copyright.txt -exec rm -- {} + || true
find /cmake/doc -empty -exec rmdir -- {} + || true
rm -rf -- \
    /cmake/man \
    /cmake/bin/cmake-gui
du -h -d1 /cmake
EOF

FROM "${DISTRO}":"${DISTRO_VERSION}" AS slim
SHELL ["/bin/bash", "-CeEuxo", "pipefail", "-c"]
ARG DEBIAN_FRONTEND=noninteractive
# - Download-related packages (bzip2, curl, gnupg, libarchive-tools, unzip, xz-utils)
#   are not necessarily needed for build, but they are small enough (< 10MB).
RUN --mount=type=cache,target=/var/cache,sharing=locked \
    --mount=type=cache,target=/var/lib/apt,sharing=locked <<EOF
du -h -d1 /usr/share/
apt-get -o Acquire::Retries=10 -qq update
apt-get -o Acquire::Retries=10 -o Dpkg::Use-Pty=0 install -y --no-install-recommends \
    autoconf \
    automake \
    binutils \
    bison \
    bzip2 \
    ca-certificates \
    curl \
    ed \
    file \
    flex \
    g++ \
    git \
    gnupg \
    jq \
    libarchive-tools \
    libtool \
    make \
    ninja-build \
    patch \
    pkg-config \
    texinfo \
    unzip \
    xz-utils \
    zstd
du -h -d1 /usr/share/
# https://wiki.ubuntu.com/ReducingDiskFootprint#Documentation
find /usr/share/doc -depth -type f ! -name copyright -exec rm -- {} + || true
find /usr/share/doc -empty -exec rmdir -- {} + || true
rm -rf -- \
    /var/log/* \
    /usr/share/{groff,info,linda,lintian,man}
# Workaround for OpenJDK installation issue: https://bugs.debian.org/cgi-bin/bugreport.cgi?bug=863199#23
mkdir -p -- /usr/share/man/man1
du -h -d1 /usr/share/
gcc --version
EOF

FROM slim AS base
SHELL ["/bin/bash", "-CeEuxo", "pipefail", "-c"]
ARG DEBIAN_FRONTEND=noninteractive
ARG DISTRO
ARG DISTRO_VERSION
ARG LLVM_VERSION
RUN --mount=type=cache,target=/var/cache,sharing=locked \
    --mount=type=cache,target=/var/lib/apt,sharing=locked <<EOF
du -h -d1 /usr/share/
case "${DISTRO}:${DISTRO_VERSION%-slim}" in
    ubuntu:18.04) LLVM_VERSION=13 ;;
    ubuntu:24.04) LLVM_VERSION=18 ;;
    debian:13) LLVM_VERSION=19 ;;
    ubuntu:25.*) LLVM_VERSION=20 ;;
    ubuntu:2[6-9].* | ubuntu:devel | debian:1[4-9] | debian:testing | debian:sid) LLVM_VERSION=21 ;;
esac
case "${DISTRO}:${DISTRO_VERSION%-slim}" in
    # LLVM version of ubuntu 24.04 is 18, debian 13 is 19
    ubuntu:24.04 | ubuntu:2[5-9].* | ubuntu:devel | debian:1[3-9] | debian:testing | debian:sid) ;;
    *)
        codename=$(grep -E '^VERSION_CODENAME=' /etc/os-release | cut -d= -f2)
        # shellcheck disable=SC2174
        mkdir -pm755 -- /etc/apt/keyrings
        # --retry-all-errors requires curl 7.71.0, but unavailable on Ubuntu 20.04.
        curl --proto '=https' --tlsv1.2 -fsSL --retry 10 --retry-connrefused https://apt.llvm.org/llvm-snapshot.gpg.key \
            | gpg --dearmor -o /etc/apt/keyrings/llvm-snapshot.gpg
        printf '%s\n' "deb [signed-by=/etc/apt/keyrings/llvm-snapshot.gpg] https://apt.llvm.org/${codename}/ llvm-toolchain-${codename}-${LLVM_VERSION} main" \
            >"/etc/apt/sources.list.d/llvm-toolchain-${codename}-${LLVM_VERSION}.list"
        ;;
esac
apt-get -o Acquire::Retries=10 -qq update
apt-get -o Acquire::Retries=10 -o Dpkg::Use-Pty=0 install -y --no-install-recommends \
    clang-"${LLVM_VERSION}" \
    libc++-"${LLVM_VERSION}"-dev \
    libc++abi-"${LLVM_VERSION}"-dev \
    libclang-"${LLVM_VERSION}"-dev \
    lld-"${LLVM_VERSION}" \
    llvm-"${LLVM_VERSION}" \
    llvm-"${LLVM_VERSION}"-dev
for tool in /usr/bin/clang*-"${LLVM_VERSION}" /usr/bin/llvm-*-"${LLVM_VERSION}" /usr/bin/*lld*-"${LLVM_VERSION}" /usr/bin/wasm-ld-"${LLVM_VERSION}"; do
    link="${tool%"-${LLVM_VERSION}"}"
    update-alternatives --install "${link}" "${link##*/}" "${tool}" 100
done
du -h -d1 /usr/share/
# https://wiki.ubuntu.com/ReducingDiskFootprint#Documentation
find /usr/share/doc -depth -type f ! -name copyright -exec rm -- {} + || true
find /usr/share/doc -empty -exec rmdir -- {} + || true
rm -rf -- \
    /var/log/* \
    /usr/share/{groff,info,linda,lintian,man}
# Workaround for OpenJDK installation issue: https://bugs.debian.org/cgi-bin/bugreport.cgi?bug=863199#23
mkdir -p -- /usr/share/man/man1
du -h -d1 /usr/share/
clang --version
EOF

FROM "${MODE:-base}" AS test
SHELL ["/bin/bash", "-CeEuxo", "pipefail", "-c"]
ARG DEBIAN_FRONTEND=noninteractive
COPY --from=cmake /cmake /cmake
RUN /cmake/bin/cmake --version

FROM "${MODE:-base}" AS final
SHELL ["/bin/bash", "-CeEuxo", "pipefail", "-c"]
ARG DEBIAN_FRONTEND=noninteractive
COPY --from=test /cmake/. /usr/local/
