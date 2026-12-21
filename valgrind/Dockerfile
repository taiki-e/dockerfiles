# syntax=docker/dockerfile:1
# SPDX-License-Identifier: Apache-2.0 OR MIT

ARG UBUNTU_VERSION=24.04
ARG BUILD_IMAGE=ubuntu:${UBUNTU_VERSION}
ARG RUNTIME_IMAGE=ubuntu:${UBUNTU_VERSION}
ARG RUNTIME_PLATFORM=${TARGETPLATFORM}
ARG RUNTIME_STAGE=runtime

FROM --platform=amd64 ${BUILD_IMAGE} as build
SHELL ["/bin/bash", "-CeEuxo", "pipefail", "-c"]
ARG DEBIAN_FRONTEND=noninteractive
ARG ARCH
ARG ENV
ARG VALGRIND_REF
RUN --mount=type=cache,target=/var/cache,sharing=locked \
    --mount=type=cache,target=/var/lib/apt,sharing=locked \
    --mount=type=bind,source=./patches,target=/tmp/patches \
    --mount=type=bind,source=./default.supp,target=/tmp/default.supp <<EOF
packages=()
packages+=(
    autoconf
    automake
    ca-certificates
    gcc
    git
    libc6-dev
    make
)
mkdir -p -- /valgrind
configure_args=(--prefix=/valgrind/)
export CFLAGS="-O2"
case "${ARCH}" in
    arm64)
        packages+=(gcc-aarch64-linux-gnu libc6-dev-arm64-cross)
        export CC=aarch64-linux-gnu-gcc
        configure_args+=(--host=aarch64-linux-gnu --enable-only64bit)
        ;;
    arm)
        packages+=(gcc-arm-linux-gnueabi libc6-dev-armel-cross)
        export CC=arm-linux-gnueabi-gcc
        # Valgrind needs ARMv7 instructions even with Debian's armel ABI.
        export CFLAGS="${CFLAGS} -march=armv7-a -mfloat-abi=soft -marm"
        configure_args+=(--host=arm-linux-gnueabi)
        ;;
    armhf)
        packages+=(gcc-arm-linux-gnueabihf libc6-dev-armhf-cross)
        export CC=arm-linux-gnueabihf-gcc
        export CFLAGS="${CFLAGS} -march=armv7-a -mfloat-abi=hard -mfpu=neon-vfpv4 -marm"
        # export CFLAGS="${CFLAGS} -march=armv8-a -mfloat-abi=hard -mfpu=neon-fp-armv8 -marm"
        configure_args+=(--host=arm-linux-gnueabihf)
        ;;
    i386)
        packages+=(gcc-i686-linux-gnu libc6-dev-i386-cross)
        export CC=i686-linux-gnu-gcc
        configure_args+=(--host=i686-linux-gnu)
        ;;
    loong64)
        packages+=(gcc-loongarch64-linux-gnu libc6-dev-loong64-cross)
        export CC=loongarch64-linux-gnu-gcc
        configure_args+=(--host=loongarch64-linux-gnu --enable-only64bit)
        ;;
    mipsel)
        packages+=(gcc-mipsel-linux-gnu libc6-dev-mipsel-cross)
        export CC=mipsel-linux-gnu-gcc
        configure_args+=(--host=mipsel-linux-gnu)
        ;;
    mips64el)
        packages+=(gcc-mips64el-linux-gnuabi64 libc6-dev-mips64el-cross)
        export CC=mips64el-linux-gnuabi64-gcc
        configure_args+=(--host=mips64el-linux-gnuabi64 --enable-only64bit)
        ;;
    ppc)
        packages+=(gcc-powerpc-linux-gnu libc6-dev-powerpc-cross)
        export CC=powerpc-linux-gnu-gcc
        configure_args+=(--host=powerpc-linux-gnu)
        ;;
    ppc64)
        packages+=(gcc-powerpc64-linux-gnu libc6-dev-ppc64-cross)
        export CC=powerpc64-linux-gnu-gcc
        configure_args+=(--host=powerpc64-linux-gnu --enable-only64bit)
        ;;
    ppc64el)
        packages+=(gcc-powerpc64le-linux-gnu libc6-dev-ppc64el-cross)
        export CC=powerpc64le-linux-gnu-gcc
        configure_args+=(--host=powerpc64le-linux-gnu --enable-only64bit)
        ;;
    riscv64)
        packages+=(gcc-riscv64-linux-gnu libc6-dev-riscv64-cross)
        export CC=riscv64-linux-gnu-gcc
        configure_args+=(--host=riscv64-linux-gnu --enable-only64bit)
        ;;
    s390x)
        packages+=(gcc-s390x-linux-gnu libc6-dev-s390x-cross)
        export CC=s390x-linux-gnu-gcc
        configure_args+=(--host=s390x-linux-gnu --enable-only64bit)
        ;;
    *) configure_args+=(--enable-only64bit)
esac
apt-get -o Acquire::Retries=10 -qq update
apt-get -o Acquire::Retries=10 -o Dpkg::Use-Pty=0 install -y --no-install-recommends \
    "${packages[@]}"
(
    CDPATH='' cd -P -- tmp
    if [[ "${ARCH}" == "loong64" ]]; then
        git init -q valgrind
        git -C valgrind fetch --depth=1 https://github.com/FreeFlyingSheep/valgrind-loongarch64.git "${VALGRIND_REF}"
        git -C valgrind checkout --detach FETCH_HEAD
    else
        # https://sourceware.org/sourceware-25-roadmap.html
        git clone --depth=1 --branch "${VALGRIND_REF}" https://git.sr.ht/~sourceware/valgrind
    fi
    CDPATH='' cd -P -- valgrind
    if [[ -f /tmp/patches/"${VALGRIND_REF}".diff ]]; then
        git apply -- /tmp/patches/"${VALGRIND_REF}".diff
    fi
    case "${ARCH}" in
        arm | armhf) git apply -- /tmp/patches/arm-common.diff ;;
    esac
    case "${ARCH}:${ENV}" in
        arm:* | armhf:cross) git apply -- /tmp/patches/arm-kuser.diff ;;
    esac
    if [[ -f /tmp/patches/"${ARCH}".diff ]]; then
        git apply -- /tmp/patches/"${ARCH}".diff
    fi
    ./autogen.sh
    ./configure "${configure_args[@]}"
    make -j"$(nproc)"
    make -j"$(nproc)" install
)
mkdir -p -- /valgrind/share/doc/valgrind
cp -- /tmp/valgrind/COPYING /valgrind/share/doc/valgrind
rm -rf -- /tmp/valgrind
cat -- /tmp/default.supp >>/valgrind/libexec/valgrind/default.supp
du -h -d1 /valgrind/
EOF

FROM ubuntu:"${UBUNTU_VERSION}" as dist
SHELL ["/bin/bash", "-CeEuxo", "pipefail", "-c"]
ARG DEBIAN_FRONTEND=noninteractive
COPY --from=build /valgrind /valgrind

FROM --platform=${RUNTIME_PLATFORM} ${RUNTIME_IMAGE} AS runtime

FROM runtime AS cross32
# 32-bit qemu-user inherits the runner's 16 MiB stack limit. Its guard page then
# overlaps the client stack Valgrind places 16 MiB below the initial SP.
ENV QEMU_STACK_SIZE=8M

FROM ${RUNTIME_STAGE}
SHELL ["/bin/bash", "-CeEuxo", "pipefail", "-c"]
ARG DEBIAN_FRONTEND=noninteractive
ARG ARCH
ARG ENV
RUN --mount=type=cache,target=/var/cache,sharing=locked \
    --mount=type=cache,target=/var/lib/apt,sharing=locked <<EOF
du -h -d1 /usr/share/
packages=()
case "${ARCH}:${ENV}" in
    i386:*)
        dpkg --add-architecture "${ARCH}"
        packages+=(g++-i686-linux-gnu libc6-dbg:"${ARCH}")
        ;;
    armhf:cross) packages+=(libc6-dbg libstdc++6) ;;
    armhf:*)
        dpkg --add-architecture "${ARCH}"
        packages+=(g++-arm-linux-gnueabihf libstdc++6:"${ARCH}" libc6-dbg:"${ARCH}")
        ;;
    *) packages+=(libc6-dbg) ;;
esac
case "${ENV}" in
    cross) ;;
    *) packages+=(ca-certificates curl g++ git) ;;
esac
apt-get -o Acquire::Retries=10 -qq update
apt-get -o Acquire::Retries=10 -o Dpkg::Use-Pty=0 install -y --no-install-recommends \
    "${packages[@]}"
du -h -d1 /usr/share/
# https://wiki.ubuntu.com/ReducingDiskFootprint#Documentation
find /usr/share/doc -depth -type f ! -name copyright ! -name COPYING -exec rm -- {} + || true
find /usr/share/doc -empty -exec rmdir -- {} + || true
rm -rf -- \
    /var/log/* \
    /usr/share/{groff,info,linda,lintian,man}
# Workaround for OpenJDK installation issue: https://bugs.debian.org/cgi-bin/bugreport.cgi?bug=863199#23
mkdir -p -- /usr/share/man/man1
du -h -d1 /usr/share/
EOF
COPY --from=build /valgrind/. /usr/local/
ENV VALGRIND_LIB=/usr/local/libexec/valgrind
ENV VALGRIND_INCLUDE=/usr/local/include
RUN <<EOF
case "${ARCH}:${ENV}" in
    ppc:cross) valgrind --error-exitcode=1 --track-origins=yes /bin/true ;;
    *:cross) valgrind --error-exitcode=1 /bin/true ;;
    i386:* | armhf:*) ;;
    *) valgrind --error-exitcode=1 /bin/true ;;
esac
EOF
