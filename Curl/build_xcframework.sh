#!/bin/bash

set -e

# ================= 配置区 =================
CURL_VERSION="8.24.0"
MACOS_TARGET="14.0"
IOS_TARGET="17.0"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="${SCRIPT_DIR}/xcframework_build"
SOURCE_DIR="${WORK_DIR}/sources"
BUILD_DIR="${WORK_DIR}/build"
OUTPUT_DIR="${SCRIPT_DIR}/xcframework"

# OpenSSL 预编译产物路径 (CI 通过环境变量覆盖，本地运行使用默认相对路径)
OPENSSL_BUILD_DIR="${OPENSSL_BUILD_DIR:-${SCRIPT_DIR}/../OpenSSL/openssl_xcframework_build}"

# 检查 OpenSSL 预编译目录是否存在
if [ ! -d "${OPENSSL_BUILD_DIR}" ]; then
    echo "Error: 未找到 OpenSSL 预编译路径: ${OPENSSL_BUILD_DIR}，请先编译 OpenSSL！"
    exit 1
fi
OPENSSL_BUILD_DIR="$(cd "${OPENSSL_BUILD_DIR}" && pwd)"

mkdir -p "${SOURCE_DIR}" "${BUILD_DIR}" "${OUTPUT_DIR}"

# 依赖检查
FOR_CMDS="curl tar xcodebuild make lipo"
for cmd in $FOR_CMDS; do
    if ! command -v $cmd &> /dev/null; then
        echo "Error: $cmd 未安装，请先安装"
        exit 1
    fi
done

# ================= 1. 源码下载 =================
echo "==> [1/3] 下载 curl 源码..."

SOURCE_ARCHIVE="${SOURCE_DIR}/curl-${CURL_VERSION}.tar.gz"
SOURCE_TREE="${SOURCE_DIR}/curl-${CURL_VERSION}"

if [ ! -d "${SOURCE_TREE}" ]; then
    if [ ! -f "${SOURCE_ARCHIVE}" ]; then
        echo "正在下载 curl (${CURL_VERSION})..."
        curl -fL "https://curl.se/download/curl-${CURL_VERSION}.tar.gz" -o "${SOURCE_ARCHIVE}"
    fi
    rm -rf "${SOURCE_TREE}"
    mkdir -p "${SOURCE_TREE}"
    tar -xzf "${SOURCE_ARCHIVE}" -C "${SOURCE_TREE}" --strip-components=1
fi

# ================= 2. 编译各架构 libcurl =================
compile_libcurl_single_arch() {
    local target_id=$1
    local arch=$2
    local sysroot=$3
    local min_flag=$4

    # 复用 OpenSSL.xcframework 的按架构产物，避免在 curl 框架里重复打包 OpenSSL
    local openssl_arch_dir="${OPENSSL_BUILD_DIR}/build/install_${target_id}"
    if [ ! -d "${openssl_arch_dir}" ]; then
        echo "Error: 找不到 OpenSSL 针对架构 [${target_id}] 的产物目录: ${openssl_arch_dir}"
        exit 1
    fi

    local bdir="${BUILD_DIR}/curl_${target_id}"
    local install_dir="${BUILD_DIR}/install_${target_id}"
    local sdk_path cc_path
    sdk_path="$(xcrun --sdk "${sysroot}" --show-sdk-path)"
    cc_path="$(xcrun --sdk "${sysroot}" --find clang)"

    # curl 的 arm64 目标使用 arm-apple-darwin host triplet
    local host_triplet="${arch}-apple-darwin"
    if [ "${arch}" = "arm64" ]; then
        host_triplet="arm-apple-darwin"
    fi

    rm -rf "${bdir}" "${install_dir}"
    mkdir -p "${bdir}" "${install_dir}"

    echo "---> 编译并安装 libcurl [Release] [${target_id}]..."

    pushd "${bdir}" > /dev/null

    # AC_EGREP_CPP/头文件探测只读取 CPPFLAGS，必须把 SDK isysroot 也带上，
    # 否则在新版 Xcode（无 /usr/include）下会误判 socket 等系统函数不可用
    CC="${cc_path}" \
    CFLAGS="${min_flag} -isysroot ${sdk_path} -arch ${arch} -Os -pipe -DNDEBUG" \
    CPPFLAGS="-I${openssl_arch_dir}/include -isysroot ${sdk_path} -arch ${arch}" \
    LDFLAGS="-arch ${arch} -isysroot ${sdk_path} -L${openssl_arch_dir}/lib" \
    PKG_CONFIG_PATH="${openssl_arch_dir}/lib/pkgconfig" \
    "${SOURCE_TREE}/configure" \
        --host="${host_triplet}" \
        --prefix="${install_dir}" \
        --disable-shared \
        --enable-static \
        --with-openssl="${openssl_arch_dir}" \
        --without-libpsl \
        --without-libidn2 \
        --without-nghttp2 \
        --without-nghttp3 \
        --without-ngtcp2 \
        --without-brotli \
        --without-zstd \
        --without-libgsasl \
        --without-gssapi \
        --disable-ldap \
        --disable-ldaps

    make -j"$(sysctl -n hw.logicalcpu_max)"
    make install

    popd > /dev/null
}

echo "==> [2/3] 编译各架构 libcurl..."
compile_libcurl_single_arch "macos-arm64"     "arm64"  "macosx"          "-mmacosx-version-min=${MACOS_TARGET}"
compile_libcurl_single_arch "macos-x86_64"    "x86_64" "macosx"          "-mmacosx-version-min=${MACOS_TARGET}"
compile_libcurl_single_arch "ios-arm64"       "arm64"  "iphoneos"        "-miphoneos-version-min=${IOS_TARGET}"
compile_libcurl_single_arch "ios-sim-arm64"   "arm64"  "iphonesimulator" "-mios-simulator-version-min=${IOS_TARGET}"

# ================= 3. 合并静态库、Headers 及最终 XCFramework =================
echo "==> [3/3] 打包生成 curl.xcframework..."

mkdir -p "${BUILD_DIR}/packaged_macos" \
         "${BUILD_DIR}/packaged_ios" \
         "${BUILD_DIR}/packaged_ios-simulator"

lipo -create \
    "${BUILD_DIR}/install_macos-arm64/lib/libcurl.a" \
    "${BUILD_DIR}/install_macos-x86_64/lib/libcurl.a" \
    -output "${BUILD_DIR}/packaged_macos/libcurl.a"

cp "${BUILD_DIR}/install_ios-arm64/lib/libcurl.a" \
   "${BUILD_DIR}/packaged_ios/libcurl.a"
cp "${BUILD_DIR}/install_ios-sim-arm64/lib/libcurl.a" \
   "${BUILD_DIR}/packaged_ios-simulator/libcurl.a"

prepare_headers() {
    local platform_name=$1
    local sample_target_id=$2
    local target_headers_dir="${BUILD_DIR}/Headers_${platform_name}"

    rm -rf "${target_headers_dir}"
    mkdir -p "${target_headers_dir}"

    # 保留 curl/ 目录层级，保证 #include <curl/curl.h> 可用
    cp -R "${BUILD_DIR}/install_${sample_target_id}/include/curl" "${target_headers_dir}/"

    # 生成 modulemap，供 Swift `import curl` 使用
    cat << 'EOF' > "${target_headers_dir}/curl/module.modulemap"
module curl {
    umbrella header "curl.h"
    exclude header "stdcheaders.h"
    export *
}
EOF
}

prepare_headers "macos" "macos-arm64"
prepare_headers "ios" "ios-arm64"
prepare_headers "ios-simulator" "ios-sim-arm64"

rm -rf "${OUTPUT_DIR}/curl.xcframework"

xcodebuild -create-xcframework \
    -library "${BUILD_DIR}/packaged_macos/libcurl.a" -headers "${BUILD_DIR}/Headers_macos" \
    -library "${BUILD_DIR}/packaged_ios/libcurl.a" -headers "${BUILD_DIR}/Headers_ios" \
    -library "${BUILD_DIR}/packaged_ios-simulator/libcurl.a" -headers "${BUILD_DIR}/Headers_ios-simulator" \
    -output "${OUTPUT_DIR}/curl.xcframework"

echo "=========================================="
echo "完成！已成功构建 Release 版 curl.xcframework"
echo "输出文件: ${OUTPUT_DIR}/curl.xcframework"
echo "=========================================="
