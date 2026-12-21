# syntax=docker/dockerfile:1
# SPDX-License-Identifier: Apache-2.0 OR MIT

ARG DEBIAN_VERSION=13
ARG LLVM_VERSION=23
ARG NODE_VERSION=26

FROM debian:"${DEBIAN_VERSION}"-slim
SHELL ["/bin/bash", "-CeEuxo", "pipefail", "-c"]
ARG DEBIAN_FRONTEND=noninteractive
ENV CARGO_HOME=/usr/local/cargo \
    PATH="/usr/local/rust/bin:/usr/local/node/bin:/usr/local/venv/bin:$PATH"
ARG LLVM_VERSION
ARG NODE_VERSION
RUN --mount=type=cache,target=/var/cache,sharing=locked \
    --mount=type=cache,target=/var/lib/apt,sharing=locked \
    --mount=type=bind,source=./install.sh,target=/tmp/install.sh <<EOF
du -h -d1 /usr/share/
apt-get -o Acquire::Retries=10 -qq update
# libicu is for pwsh.
apt-get -o Acquire::Retries=10 -o Dpkg::Use-Pty=0 install -y --no-install-recommends \
    binutils \
    ca-certificates \
    curl \
    git \
    gnupg \
    jq \
    libicu76 \
    libstdc++6 \
    python3-venv \
    xz-utils
du -h -d1 /usr/share/

codename=$(grep -E '^VERSION_CODENAME=' /etc/os-release | cut -d= -f2)
# shellcheck disable=SC2174
mkdir -pm755 -- /etc/apt/keyrings
curl --proto '=https' --tlsv1.2 -fsSL --retry 10 --retry-all-errors https://apt.llvm.org/llvm-snapshot.gpg.key \
    | gpg --dearmor -o /etc/apt/keyrings/llvm-snapshot.gpg
printf '%s\n' "deb [signed-by=/etc/apt/keyrings/llvm-snapshot.gpg] https://apt.llvm.org/${codename}/ llvm-toolchain-${codename}-${LLVM_VERSION} main" \
    >"/etc/apt/sources.list.d/llvm-toolchain-${codename}-${LLVM_VERSION}.list"
curl --proto '=https' --tlsv1.2 -fsSL --retry 10 --retry-all-errors https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key \
    | gpg --dearmor -o /etc/apt/keyrings/nodesource.gpg
printf '%s\n' "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_${NODE_VERSION}.x nodistro main" \
    >"/etc/apt/sources.list.d/nodesource-${NODE_VERSION}.list"
apt-get -o Acquire::Retries=10 -qq update
apt-get -o Acquire::Retries=10 -o Dpkg::Use-Pty=0 install -y --no-install-recommends \
    clang-format-"${LLVM_VERSION}" \
    nodejs
for tool in /usr/bin/clang*-"${LLVM_VERSION}"; do
    link="${tool%"-${LLVM_VERSION}"}"
    update-alternatives --install "${link}" "${link##*/}" "${tool}" 100
done
clang-format --version
mkdir -p -- install-action
(
    CDPATH='' cd -P -- install-action
    git clone https://github.com/taiki-e/install-action.git --branch manifest-schema-0.3 manifests
    (
        CDPATH='' cd -P -- manifests
        commit=$({ git --no-pager log --before="14 days ago" || true; } | head -1 | cut -d' ' -f2)
        git checkout "${commit}"
    )
    cp -- /tmp/install.sh ./
    # We need to use nightly rustfmt because we use the unstable formatting options of rustfmt.
    export RUSTUP_HOME="${PWD}/rustup" CARGO_HOME="${PWD}/cargo"
    INPUT_TOOL=parse-dockerfile,rust@nightly+rustfmt,shfmt,shellcheck,taplo,zizmor \
        ./install.sh
    # We use only `rustfmt` and `cargo metadata`.
    rustfmt=$("${CARGO_HOME}/bin/rustup" which rustfmt)
    toolchain="${rustfmt%/bin/rustfmt}"
    mkdir -p -- /usr/local/rust/{bin,lib,share}
    mv -- "${toolchain}"/bin/{cargo,rustc,rustfmt} /usr/local/rust/bin/
    mv -- "${toolchain}"/lib/*.so* /usr/local/rust/lib/
    mv -- "${toolchain}"/share/doc /usr/local/rust/share/
)
rm -rf -- install-action
dpkg_arch=$(dpkg --print-architecture)
# https://github.com/PowerShell/PowerShell/releases
pwsh_version=7.7.0
case "${dpkg_arch##*-}" in
    arm64)
        pwsh_arch=arm64
        hash=e59c89776eaa59790d44b3edd14277435225ab08b6e7603763101b89de83d935
        ;;
    amd64)
        pwsh_arch=x64
        hash=c89d9c682d2c403dfe726f3df948e359675235a5bd6fab535776de69729ca0cb
        ;;
    *) printf >&2 'unsupported architecture %s\n' "'${dpkg_arch}'" && exit 1 ;;
esac
mkdir -p -- /usr/local/pwsh
curl --proto '=https' --tlsv1.2 -fsSL --retry 10 --retry-all-errors -o pwsh.tar.gz "https://github.com/PowerShell/PowerShell/releases/download/v${pwsh_version}/powershell-${pwsh_version}-linux-${pwsh_arch}.tar.gz"
sha256sum -c <<<"${hash}  pwsh.tar.gz"
tar xf pwsh.tar.gz -C /usr/local/pwsh
rm -- pwsh.tar.gz
chmod +x /usr/local/pwsh/pwsh
ln -s -- /usr/local/pwsh/pwsh /usr/local/bin/pwsh

strip --strip-unneeded \
    /usr/bin/node \
    /usr/local/rust/bin/{cargo,rustc,rustfmt} \
    /usr/local/rust/lib/{libLLVM.so.*,librustc_driver-*.so}
rustfmt --version
cargo --version
node --version

apt-get -qq -o Dpkg::Use-Pty=0 purge -y --auto-remove \
    binutils \
    curl \
    git \
    gnupg \
    xz-utils
du -h -d1 /usr/share
# https://wiki.ubuntu.com/ReducingDiskFootprint#Documentation
find /usr/share/doc -depth -type f ! -name copyright -exec rm -- {} + || true
find /usr/share/doc -empty -exec rmdir -- {} + || true
rm -rf -- \
    /var/log/* \
    /usr/include/node \
    /usr/share/{groff,info,linda,lintian,man}
# Workaround for OpenJDK installation issue: https://bugs.debian.org/cgi-bin/bugreport.cgi?bug=863199#23
mkdir -p -- /usr/share/man/man1
du -h -d1 /usr/share/
EOF
RUN --mount=type=tmpfs,target=/root/.npm <<EOF
npm --version
npm config set min-release-age=14 --location=global
npm config set ignore-scripts=true --location=global
npm config set allow-git=none --location=global
npm config set allow-remote=none --location=global
npm config set engine-strict=true --location=global
npm config set strict-peer-deps=true --location=global
npm install cspell --location=global
npm install prettier --location=global
npm install markdownlint-cli2 --location=global
EOF
RUN <<EOF
python3 -m venv /usr/local/venv
/usr/local/venv/bin/pip --version
# --uploaded-prior-to with duration in days requires pip 26.1.
/usr/local/venv/bin/pip install --no-cache-dir --upgrade pip
/usr/local/venv/bin/pip install --no-cache-dir --uploaded-prior-to=P14D yq
/usr/local/venv/bin/pip uninstall --yes pip
EOF
RUN <<EOF
pwsh -Command 'Set-PSRepository -Name PSGallery -InstallationPolicy Trusted; Install-Module -Name PSScriptAnalyzer -Scope AllUsers; Set-PSRepository -Name PSGallery -InstallationPolicy Untrusted'
# Only opt-in compatibility rules use these PowerShell version profiles.
rm -rf -- /usr/local/share/powershell/Modules/PSScriptAnalyzer/*/compatibility_profiles
EOF
COPY /checks /checks
