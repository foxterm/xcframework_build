#!/bin/bash

set -e

# ================= 配置区 =================
LIBGIT2_VERSION="2.0.0"
MACOS_TARGET="14.0"
IOS_TARGET="17.0"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="${SCRIPT_DIR}/xcframework_build"
SOURCE_DIR="${WORK_DIR}/sources"
BUILD_DIR="${WORK_DIR}/build"
OUTPUT_DIR="${SCRIPT_DIR}/xcframework"

# OpenSSL / libssh2 预编译产物路径 (CI 通过环境变量覆盖，本地运行使用默认相对路径)
OPENSSL_BUILD_DIR="${OPENSSL_BUILD_DIR:-${SCRIPT_DIR}/../OpenSSL/openssl_xcframework_build}"
LIBSSH2_BUILD_DIR="${LIBSSH2_BUILD_DIR:-${SCRIPT_DIR}/../LibSSH2/xcframework_build}"

if [ ! -d "${OPENSSL_BUILD_DIR}" ]; then
    echo "Error: 未找到 OpenSSL 预编译路径: ${OPENSSL_BUILD_DIR}，请先编译 OpenSSL！"
    exit 1
fi
OPENSSL_BUILD_DIR="$(cd "${OPENSSL_BUILD_DIR}" && pwd)"

if [ ! -d "${LIBSSH2_BUILD_DIR}" ]; then
    echo "Error: 未找到 libssh2 预编译路径: ${LIBSSH2_BUILD_DIR}，请先编译 libssh2！"
    exit 1
fi
LIBSSH2_BUILD_DIR="$(cd "${LIBSSH2_BUILD_DIR}" && pwd)"

mkdir -p "${SOURCE_DIR}" "${BUILD_DIR}" "${OUTPUT_DIR}"

# 依赖检查
FOR_CMDS="cmake ninja pkg-config curl tar xcodebuild lipo"
for cmd in $FOR_CMDS; do
    if ! command -v $cmd &> /dev/null; then
        echo "Error: $cmd 未安装，请先安装"
        exit 1
    fi
done

# ================= 1. 源码下载 =================
echo "==> [1/3] 下载 libgit2 源码..."

SOURCE_ARCHIVE="${SOURCE_DIR}/libgit2-${LIBGIT2_VERSION}.tar.gz"
SOURCE_TREE="${SOURCE_DIR}/libgit2-${LIBGIT2_VERSION}"

if [ ! -d "${SOURCE_TREE}" ]; then
    if [ ! -f "${SOURCE_ARCHIVE}" ]; then
        echo "正在下载 libgit2 (${LIBGIT2_VERSION})..."
        curl -fL "https://github.com/libgit2/libgit2/archive/refs/tags/v${LIBGIT2_VERSION}.tar.gz" \
            -o "${SOURCE_ARCHIVE}"
    fi
    rm -rf "${SOURCE_TREE}"
    mkdir -p "${SOURCE_TREE}"
    tar -xzf "${SOURCE_ARCHIVE}" -C "${SOURCE_TREE}" --strip-components=1
fi

# ================= 2. 编译各架构 libgit2 =================
compile_libgit2_single_arch() {
    local target_id=$1
    local arch=$2
    local sysroot=$3
    local min_flag=$4

    local openssl_arch_dir="${OPENSSL_BUILD_DIR}/build/install_${target_id}"
    if [ ! -d "${openssl_arch_dir}" ]; then
        echo "Error: 找不到 OpenSSL 针对架构 [${target_id}] 的产物目录: ${openssl_arch_dir}"
        exit 1
    fi

    local libssh2_arch_dir="${LIBSSH2_BUILD_DIR}/build/install_${target_id}"
    if [ ! -f "${libssh2_arch_dir}/lib/libssh2.a" ]; then
        echo "Error: 找不到 libssh2 针对架构 [${target_id}] 的产物: ${libssh2_arch_dir}/lib/libssh2.a"
        exit 1
    fi

    local bdir="${BUILD_DIR}/libgit2_${target_id}"
    local install_dir="${BUILD_DIR}/install_${target_id}"
    local sdk_path; sdk_path="$(xcrun --sdk "${sysroot}" --show-sdk-path)"

    local platform_args=()
    case "${sysroot}" in
        iphoneos|iphonesimulator)
            platform_args=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="${sysroot}" -DCMAKE_OSX_DEPLOYMENT_TARGET="${IOS_TARGET}")
            ;;
        *)
            platform_args=(-DCMAKE_OSX_SYSROOT="${sysroot}" -DCMAKE_OSX_DEPLOYMENT_TARGET="${MACOS_TARGET}")
            ;;
    esac

    rm -rf "${bdir}" "${install_dir}"
    mkdir -p "${bdir}" "${install_dir}"

    echo "---> 编译 libgit2 [Release] [${target_id}]..."

    PKG_CONFIG_PATH="${libssh2_arch_dir}/lib/pkgconfig:${openssl_arch_dir}/lib/pkgconfig" \
    cmake -B "${bdir}" -S "${SOURCE_TREE}" -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_C_FLAGS_RELEASE="-Os -DNDEBUG" \
        -DCMAKE_INSTALL_PREFIX="${install_dir}" \
        -DCMAKE_OSX_ARCHITECTURES="${arch}" \
        "${platform_args[@]}" \
        -DCMAKE_C_FLAGS="${min_flag}" \
        -DBUILD_SHARED_LIBS=OFF \
        -DBUILD_TESTS=OFF \
        -DBUILD_CLI=OFF \
        -DBUILD_EXAMPLES=OFF \
        -DBUILD_BENCHMARKS=OFF \
        -DBUILD_FUZZERS=OFF \
        -DUSE_SSH=libssh2 \
        -DUSE_HTTPS=OpenSSL \
        -DUSE_COMPRESSION=zlib \
        -DOPENSSL_ROOT_DIR="${openssl_arch_dir}" \
        -DOPENSSL_INCLUDE_DIR="${openssl_arch_dir}/include" \
        -DOPENSSL_SSL_LIBRARY="${openssl_arch_dir}/lib/libssl.a" \
        -DOPENSSL_CRYPTO_LIBRARY="${openssl_arch_dir}/lib/libcrypto.a" \
        -DLIBSSH2_INCLUDE_DIR="${libssh2_arch_dir}/include" \
        -DLIBSSH2_LIBRARY="${libssh2_arch_dir}/lib/libssh2.a" \
        -DZLIB_INCLUDE_DIR="${sdk_path}/usr/include" \
        -DZLIB_LIBRARY="${sdk_path}/usr/lib/libz.tbd" \
        -DCMAKE_REQUIRED_LIBRARIES="${openssl_arch_dir}/lib/libcrypto.a;${openssl_arch_dir}/lib/libssl.a;z" \
        -DCMAKE_PREFIX_PATH="${libssh2_arch_dir};${openssl_arch_dir}"

    cmake --build "${bdir}" --target install
}

echo "==> [2/3] 编译各架构 libgit2..."
compile_libgit2_single_arch "macos-arm64" "arm64" "macosx" "-mmacosx-version-min=${MACOS_TARGET}"
compile_libgit2_single_arch "macos-x86_64" "x86_64" "macosx" "-mmacosx-version-min=${MACOS_TARGET}"
compile_libgit2_single_arch "ios-arm64" "arm64" "iphoneos" "-miphoneos-version-min=${IOS_TARGET}"
compile_libgit2_single_arch "ios-sim-arm64" "arm64" "iphonesimulator" "-mios-simulator-version-min=${IOS_TARGET}"

# ================= 3. 打包生成 libgit2.xcframework =================
echo "==> [3/3] 打包生成 libgit2.xcframework..."

mkdir -p "${BUILD_DIR}/packaged_macos" \
         "${BUILD_DIR}/packaged_ios" \
         "${BUILD_DIR}/packaged_ios-simulator"

lipo -create \
    "${BUILD_DIR}/install_macos-arm64/lib/libgit2.a" \
    "${BUILD_DIR}/install_macos-x86_64/lib/libgit2.a" \
    -output "${BUILD_DIR}/packaged_macos/libgit2.a"

cp "${BUILD_DIR}/install_ios-arm64/lib/libgit2.a" \
   "${BUILD_DIR}/packaged_ios/libgit2.a"
cp "${BUILD_DIR}/install_ios-sim-arm64/lib/libgit2.a" \
   "${BUILD_DIR}/packaged_ios-simulator/libgit2.a"

prepare_headers() {
    local platform_name=$1
    local sample_target_id=$2
    local target_headers_dir="${BUILD_DIR}/Headers_${platform_name}"
    local include_dir="${BUILD_DIR}/install_${sample_target_id}/include"

    rm -rf "${target_headers_dir}"
    mkdir -p "${target_headers_dir}/libgit2"

    # 模块头文件放在 Headers/libgit2，module.modulemap 与头文件同目录（与 CSSH / curl 一致）
    cp "${include_dir}/git2.h" "${target_headers_dir}/libgit2/"
    cp -R "${include_dir}/git2" "${target_headers_dir}/libgit2/"

    # 使用 umbrella 目录，把 git2/sys 下的公开头文件也纳入模块
    cat << 'EOF' > "${target_headers_dir}/libgit2/module.modulemap"
module libgit2 {
    umbrella "."
    export *
}
EOF

    # 模块目录内头文件自包含：把 "git2/..." 引用改为相对当前文件的路径，
    # 避免为了 #include <git2/...> 在 Headers 根目录再复制一份头文件。
    python3 - "${target_headers_dir}/libgit2" <<'PY'
import os
import re
import sys

module_dir = sys.argv[1]
git2_include = re.compile(
    r'^([ \t]*#[ \t]*include[ \t]*)[<"]git2/([^">]+)[">]', re.MULTILINE
)
git2_header_include = re.compile(
    r'^([ \t]*#[ \t]*include[ \t]*)[<"]git2\.h[">]', re.MULTILINE
)

for dirpath, _, filenames in os.walk(module_dir):
    for filename in filenames:
        if not filename.endswith(".h"):
            continue
        path = os.path.join(dirpath, filename)
        with open(path, "r", encoding="utf-8") as handle:
            text = handle.read()

        def replace_include(match, target):
            relative = os.path.relpath(target, os.path.dirname(path))
            return f'{match.group(1)}"{relative}"'

        text = git2_include.sub(
            lambda match: replace_include(
                match, os.path.join(module_dir, "git2", match.group(2))
            ),
            text,
        )
        text = git2_header_include.sub(
            lambda match: replace_include(match, os.path.join(module_dir, "git2.h")),
            text,
        )

        with open(path, "w", encoding="utf-8") as handle:
            handle.write(text)
PY
}

prepare_headers "macos" "macos-arm64"
prepare_headers "ios" "ios-arm64"
prepare_headers "ios-simulator" "ios-sim-arm64"

rm -rf "${OUTPUT_DIR}/libgit2.xcframework"

xcodebuild -create-xcframework \
    -library "${BUILD_DIR}/packaged_macos/libgit2.a" -headers "${BUILD_DIR}/Headers_macos" \
    -library "${BUILD_DIR}/packaged_ios/libgit2.a" -headers "${BUILD_DIR}/Headers_ios" \
    -library "${BUILD_DIR}/packaged_ios-simulator/libgit2.a" -headers "${BUILD_DIR}/Headers_ios-simulator" \
    -output "${OUTPUT_DIR}/libgit2.xcframework"

echo "=========================================="
echo "完成！已成功构建 Release 版 libgit2.xcframework"
echo "输出文件: ${OUTPUT_DIR}/libgit2.xcframework"
echo "=========================================="
