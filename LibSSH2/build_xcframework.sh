#!/bin/bash

set -e

# ================= 配置区 =================
LIBSSH2_VERSION="1.11.1"
MACOS_TARGET="14.0"
IOS_TARGET="17.0"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="${SCRIPT_DIR}/xcframework_build"
SOURCE_DIR="${WORK_DIR}/sources"
BUILD_DIR="${WORK_DIR}/build"
OUTPUT_DIR="${SCRIPT_DIR}/xcframework"

# OpenSSL 预编译产物路径 (CI 通过环境变量覆盖，本地运行使用默认相对路径)
OPENSSL_BUILD_DIR="${OPENSSL_BUILD_DIR:-${SCRIPT_DIR}/../OpenSSL/openssl_xcframework_build}"

if [ ! -d "${OPENSSL_BUILD_DIR}" ]; then
    echo "Error: 未找到 OpenSSL 预编译路径: ${OPENSSL_BUILD_DIR}，请先编译 OpenSSL！"
    exit 1
fi
OPENSSL_BUILD_DIR="$(cd "${OPENSSL_BUILD_DIR}" && pwd)"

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
echo "==> [1/3] 下载 libssh2 源码..."

SOURCE_ARCHIVE="${SOURCE_DIR}/libssh2-${LIBSSH2_VERSION}.tar.gz"
SOURCE_TREE="${SOURCE_DIR}/libssh2-${LIBSSH2_VERSION}"

if [ ! -d "${SOURCE_TREE}" ]; then
    if [ ! -f "${SOURCE_ARCHIVE}" ]; then
        echo "正在下载 libssh2 (${LIBSSH2_VERSION})..."
        curl -fL "https://github.com/libssh2/libssh2/releases/download/libssh2-${LIBSSH2_VERSION}/libssh2-${LIBSSH2_VERSION}.tar.gz" \
            -o "${SOURCE_ARCHIVE}"
    fi
    rm -rf "${SOURCE_TREE}"
    mkdir -p "${SOURCE_TREE}"
    tar -xzf "${SOURCE_ARCHIVE}" -C "${SOURCE_TREE}" --strip-components=1
fi

# ================= 2. 编译各架构 libssh2 =================
compile_libssh2_single_arch() {
    local target_id=$1
    local arch=$2
    local sysroot=$3
    local min_flag=$4

    local openssl_arch_dir="${OPENSSL_BUILD_DIR}/build/install_${target_id}"
    if [ ! -d "${openssl_arch_dir}" ]; then
        echo "Error: 找不到 OpenSSL 针对架构 [${target_id}] 的产物目录: ${openssl_arch_dir}"
        exit 1
    fi

    local bdir="${BUILD_DIR}/libssh2_${target_id}"
    local install_dir="${BUILD_DIR}/install_${target_id}"
    local target_out="${BUILD_DIR}/packaged_${target_id}"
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

    rm -rf "${bdir}" "${install_dir}" "${target_out}"
    mkdir -p "${bdir}" "${install_dir}" "${target_out}"

    echo "---> 编译 libssh2 [Release] [${target_id}]..."

    cmake -B "${bdir}" -S "${SOURCE_TREE}" -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_C_FLAGS_RELEASE="-Os -DNDEBUG" \
        -DCMAKE_INSTALL_PREFIX="${install_dir}" \
        -DCMAKE_OSX_ARCHITECTURES="${arch}" \
        "${platform_args[@]}" \
        -DCMAKE_C_FLAGS="${min_flag}" \
        -DBUILD_SHARED_LIBS=OFF \
        -DBUILD_STATIC_LIBS=ON \
        -DBUILD_EXAMPLES=OFF \
        -DBUILD_TESTING=OFF \
        -DCRYPTO_BACKEND=OpenSSL \
        -DOPENSSL_INCLUDE_DIR="${openssl_arch_dir}/include" \
        -DOPENSSL_CRYPTO_LIBRARY="${openssl_arch_dir}/lib/libcrypto.a" \
        -DOPENSSL_SSL_LIBRARY="${openssl_arch_dir}/lib/libssl.a" \
        -DENABLE_ZLIB_COMPRESSION=ON \
        -DZLIB_INCLUDE_DIR="${sdk_path}/usr/include" \
        -DZLIB_LIBRARY="${sdk_path}/usr/lib/libz.tbd"

    cmake --build "${bdir}" --target install
    cp "${install_dir}/lib/libssh2.a" "${target_out}/libssh2.a"
}

echo "==> [2/3] 编译各架构 libssh2..."
compile_libssh2_single_arch "macos-arm64" "arm64" "macosx" "-mmacosx-version-min=${MACOS_TARGET}"
compile_libssh2_single_arch "macos-x86_64" "x86_64" "macosx" "-mmacosx-version-min=${MACOS_TARGET}"
compile_libssh2_single_arch "ios-arm64" "arm64" "iphoneos" "-miphoneos-version-min=${IOS_TARGET}"
compile_libssh2_single_arch "ios-sim-arm64" "arm64" "iphonesimulator" "-mios-simulator-version-min=${IOS_TARGET}"

# ================= 3. 打包生成 libssh2.xcframework =================
echo "==> [3/3] 打包生成 libssh2.xcframework..."

mkdir -p "${BUILD_DIR}/packaged_macos" \
         "${BUILD_DIR}/packaged_ios" \
         "${BUILD_DIR}/packaged_ios-simulator"

lipo -create \
    "${BUILD_DIR}/packaged_macos-arm64/libssh2.a" \
    "${BUILD_DIR}/packaged_macos-x86_64/libssh2.a" \
    -output "${BUILD_DIR}/packaged_macos/libssh2.a"

cp "${BUILD_DIR}/packaged_ios-arm64/libssh2.a" \
   "${BUILD_DIR}/packaged_ios/libssh2.a"
cp "${BUILD_DIR}/packaged_ios-sim-arm64/libssh2.a" \
   "${BUILD_DIR}/packaged_ios-simulator/libssh2.a"

prepare_headers() {
    local platform_name=$1
    local sample_target_id=$2
    local target_headers_dir="${BUILD_DIR}/Headers_${platform_name}"
    local include_dir="${BUILD_DIR}/install_${sample_target_id}/include"

    rm -rf "${target_headers_dir}"
    mkdir -p "${target_headers_dir}/libssh2"

    # 模块头文件放在 Headers/libssh2，module.modulemap 与头文件同目录（与 CSSH / curl 一致）
    cp "${include_dir}/libssh2.h" "${include_dir}/libssh2_publickey.h" \
       "${include_dir}/libssh2_sftp.h" "${target_headers_dir}/libssh2/"

    # 生成 umbrella header，供 Swift `import libssh2` 使用
    cat << 'EOF' > "${target_headers_dir}/libssh2/ssh2.h"
#include "libssh2.h"
#include "libssh2_publickey.h"
#include "libssh2_sftp.h"
EOF

    cat << 'EOF' > "${target_headers_dir}/libssh2/module.modulemap"
module libssh2 {
    umbrella header "ssh2.h"
    export *
}
EOF

    # 根目录保留转发头，兼容现有 #include <libssh2.h> 写法
    for header in libssh2.h libssh2_publickey.h libssh2_sftp.h ssh2.h; do
        printf '#include <libssh2/%s>\n' "${header}" > "${target_headers_dir}/${header}"
    done
}

prepare_headers "macos" "macos-arm64"
prepare_headers "ios" "ios-arm64"
prepare_headers "ios-simulator" "ios-sim-arm64"

rm -rf "${OUTPUT_DIR}/libssh2.xcframework"

xcodebuild -create-xcframework \
    -library "${BUILD_DIR}/packaged_macos/libssh2.a" -headers "${BUILD_DIR}/Headers_macos" \
    -library "${BUILD_DIR}/packaged_ios/libssh2.a" -headers "${BUILD_DIR}/Headers_ios" \
    -library "${BUILD_DIR}/packaged_ios-simulator/libssh2.a" -headers "${BUILD_DIR}/Headers_ios-simulator" \
    -output "${OUTPUT_DIR}/libssh2.xcframework"

echo "=========================================="
echo "完成！已成功构建 Release 版 libssh2.xcframework"
echo "输出文件: ${OUTPUT_DIR}/libssh2.xcframework"
echo "=========================================="
