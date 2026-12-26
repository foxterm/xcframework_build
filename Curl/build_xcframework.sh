#!/bin/bash

set -e

# ================= 配置区 =================
CURL_VERSION="8.24.0"
MACOS_TARGET="14.0"
IOS_TARGET="17.0"

# 可选依赖版本（全部静态编译并合并进 libcurl.a，使用方无需单独链接）
BROTLI_VERSION="1.2.1"
ZSTD_VERSION="1.6.0"
NGHTTP2_VERSION="1.72.0"
NGHTTP3_VERSION="1.20.0"
NGTCP2_VERSION="1.27.0"
LIBIDN2_VERSION="2.3.8"
LIBPSL_VERSION="0.23.3"
LIBSSH2_VERSION="1.11.1"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="${SCRIPT_DIR}/xcframework_build"
SOURCE_DIR="${WORK_DIR}/sources"
DEPS_DIR="${WORK_DIR}/deps"
BUILD_DIR="${WORK_DIR}/build"
OUTPUT_DIR="${SCRIPT_DIR}/xcframework"

# OpenSSL 预编译产物路径 (CI 通过环境变量覆盖，本地运行使用默认相对路径)
OPENSSL_BUILD_DIR="${OPENSSL_BUILD_DIR:-${SCRIPT_DIR}/../OpenSSL/openssl_xcframework_build}"
OPENSSL_SCRIPT="${SCRIPT_DIR}/../OpenSSL/build_xcframework.sh"

# 检查 OpenSSL 预编译目录是否存在
if [ ! -d "${OPENSSL_BUILD_DIR}" ]; then
    echo "Error: 未找到 OpenSSL 预编译路径: ${OPENSSL_BUILD_DIR}，请先编译 OpenSSL！"
    exit 1
fi
OPENSSL_BUILD_DIR="$(cd "${OPENSSL_BUILD_DIR}" && pwd)"

mkdir -p "${SOURCE_DIR}" "${DEPS_DIR}" "${BUILD_DIR}" "${OUTPUT_DIR}"

# 依赖检查
FOR_CMDS="cmake ninja pkg-config python3 curl tar xcodebuild make lipo"
for cmd in $FOR_CMDS; do
    if ! command -v $cmd &> /dev/null; then
        echo "Error: $cmd 未安装，请先安装"
        exit 1
    fi
done

# 依赖构建缓存戳：本脚本或 OpenSSL 构建配置变化时自动重编可选依赖
DEPS_STAMP="$(shasum -a 256 "${BASH_SOURCE[0]}" "${OPENSSL_SCRIPT}" 2>/dev/null | shasum -a 256 | awk '{print $1}')"

# ================= 1. 源码下载 =================
echo "==> [1/4] 下载 curl 及可选依赖源码..."

ensure_source() {
    local dir=$1 archive=$2 url=$3
    if [ ! -d "${dir}" ]; then
        if [ ! -f "${archive}" ]; then
            echo "正在下载 $(basename "${archive}")..."
            curl -fL "${url}" -o "${archive}"
        fi
        rm -rf "${dir}"
        mkdir -p "${dir}"
        tar -xf "${archive}" -C "${dir}" --strip-components=1
    fi
}

CURL_SOURCE_ARCHIVE="${SOURCE_DIR}/curl-${CURL_VERSION}.tar.gz"
CURL_SOURCE_TREE="${SOURCE_DIR}/curl-${CURL_VERSION}"
ensure_source "${CURL_SOURCE_TREE}" "${CURL_SOURCE_ARCHIVE}" \
    "https://curl.se/download/curl-${CURL_VERSION}.tar.gz"

BROTLI_SOURCE="${SOURCE_DIR}/brotli-${BROTLI_VERSION}"
ZSTD_SOURCE="${SOURCE_DIR}/zstd-${ZSTD_VERSION}"
NGHTTP2_SOURCE="${SOURCE_DIR}/nghttp2-${NGHTTP2_VERSION}"
NGHTTP3_SOURCE="${SOURCE_DIR}/nghttp3-${NGHTTP3_VERSION}"
NGTCP2_SOURCE="${SOURCE_DIR}/ngtcp2-${NGTCP2_VERSION}"
LIBIDN2_SOURCE="${SOURCE_DIR}/libidn2-${LIBIDN2_VERSION}"
LIBPSL_SOURCE="${SOURCE_DIR}/libpsl-${LIBPSL_VERSION}"
LIBSSH2_SOURCE="${SOURCE_DIR}/libssh2-${LIBSSH2_VERSION}"

ensure_source "${BROTLI_SOURCE}" "${SOURCE_DIR}/brotli-${BROTLI_VERSION}.tar.gz" \
    "https://github.com/google/brotli/archive/refs/tags/v${BROTLI_VERSION}.tar.gz"
ensure_source "${ZSTD_SOURCE}" "${SOURCE_DIR}/zstd-${ZSTD_VERSION}.tar.gz" \
    "https://github.com/facebook/zstd/releases/download/v${ZSTD_VERSION}/zstd-${ZSTD_VERSION}.tar.gz"
ensure_source "${NGHTTP2_SOURCE}" "${SOURCE_DIR}/nghttp2-${NGHTTP2_VERSION}.tar.gz" \
    "https://github.com/nghttp2/nghttp2/releases/download/v${NGHTTP2_VERSION}/nghttp2-${NGHTTP2_VERSION}.tar.gz"
ensure_source "${NGHTTP3_SOURCE}" "${SOURCE_DIR}/nghttp3-${NGHTTP3_VERSION}.tar.gz" \
    "https://github.com/ngtcp2/nghttp3/releases/download/v${NGHTTP3_VERSION}/nghttp3-${NGHTTP3_VERSION}.tar.gz"
ensure_source "${NGTCP2_SOURCE}" "${SOURCE_DIR}/ngtcp2-${NGTCP2_VERSION}.tar.gz" \
    "https://github.com/ngtcp2/ngtcp2/releases/download/v${NGTCP2_VERSION}/ngtcp2-${NGTCP2_VERSION}.tar.gz"
ensure_source "${LIBIDN2_SOURCE}" "${SOURCE_DIR}/libidn2-${LIBIDN2_VERSION}.tar.gz" \
    "https://ftp.gnu.org/gnu/libidn/libidn2-${LIBIDN2_VERSION}.tar.gz"
ensure_source "${LIBPSL_SOURCE}" "${SOURCE_DIR}/libpsl-${LIBPSL_VERSION}.tar.gz" \
    "https://github.com/rockdaboot/libpsl/releases/download/${LIBPSL_VERSION}/libpsl-${LIBPSL_VERSION}.tar.gz"
ensure_source "${LIBSSH2_SOURCE}" "${SOURCE_DIR}/libssh2-${LIBSSH2_VERSION}.tar.gz" \
    "https://github.com/libssh2/libssh2/releases/download/libssh2-${LIBSSH2_VERSION}/libssh2-${LIBSSH2_VERSION}.tar.gz"

# ================= 2. 编译可选依赖 =================
compile_deps_single_arch() {
    local target_id=$1 arch=$2 sysroot=$3 min_flag=$4

    local openssl_arch_dir="${OPENSSL_BUILD_DIR}/build/install_${target_id}"
    if [ ! -d "${openssl_arch_dir}" ]; then
        echo "Error: 找不到 OpenSSL 针对架构 [${target_id}] 的产物目录: ${openssl_arch_dir}"
        exit 1
    fi

    local deps="${DEPS_DIR}/${target_id}"
    local bdir="${BUILD_DIR}/deps/${target_id}"
    local stamp="${deps}/.build-stamp"

    if [ -f "${stamp}" ] && [ "$(cat "${stamp}")" = "${DEPS_STAMP}" ] \
        && [ -f "${deps}/lib/libngtcp2_crypto_ossl.a" ]; then
        echo "---> 依赖库已是最新 [${target_id}]，跳过编译"
        return
    fi

    rm -rf "${deps}" "${bdir}"
    mkdir -p "${deps}" "${bdir}"

    echo "---> 编译 curl 可选依赖 [${target_id}]..."

    local sdk_path cc_path
    sdk_path="$(xcrun --sdk "${sysroot}" --show-sdk-path)"
    cc_path="$(xcrun --sdk "${sysroot}" --find clang)"

    local host_triplet="${arch}-apple-darwin"
    if [ "${arch}" = "arm64" ]; then
        host_triplet="arm-apple-darwin"
    fi

    local cmake_platform_args=()
    case "${sysroot}" in
        iphoneos|iphonesimulator)
            cmake_platform_args=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="${sysroot}" -DCMAKE_OSX_DEPLOYMENT_TARGET="${IOS_TARGET}")
            ;;
        *)
            cmake_platform_args=(-DCMAKE_OSX_SYSROOT="${sysroot}" -DCMAKE_OSX_DEPLOYMENT_TARGET="${MACOS_TARGET}")
            ;;
    esac

    local cmake_common=(
        -G Ninja
        -DCMAKE_BUILD_TYPE=Release
        -DCMAKE_C_FLAGS_RELEASE="-Os -DNDEBUG"
        -DCMAKE_INSTALL_PREFIX="${deps}"
        -DCMAKE_OSX_ARCHITECTURES="${arch}"
        -DBUILD_SHARED_LIBS=OFF
        "${cmake_platform_args[@]}"
    )

    # Brotli (Content-Encoding)
    cmake -B "${bdir}/brotli" -S "${BROTLI_SOURCE}" "${cmake_common[@]}" \
        -DBROTLI_BUILD_TOOLS=OFF -DBROTLI_DISABLE_TESTS=ON
    cmake --build "${bdir}/brotli" --target install

    # zstd (Content-Encoding)
    cmake -B "${bdir}/zstd" -S "${ZSTD_SOURCE}/build/cmake" "${cmake_common[@]}" \
        -DZSTD_BUILD_SHARED=OFF -DZSTD_BUILD_STATIC=ON \
        -DZSTD_BUILD_PROGRAMS=OFF -DZSTD_BUILD_TESTS=OFF -DZSTD_BUILD_CONTRIB=OFF
    cmake --build "${bdir}/zstd" --target install

    # nghttp2 (HTTP/2)
    cmake -B "${bdir}/nghttp2" -S "${NGHTTP2_SOURCE}" "${cmake_common[@]}" \
        -DENABLE_LIB_ONLY=ON -DBUILD_STATIC_LIBS=ON
    cmake --build "${bdir}/nghttp2" --target install

    # libssh2 (SCP/SFTP)
    cmake -B "${bdir}/libssh2" -S "${LIBSSH2_SOURCE}" "${cmake_common[@]}" \
        -DBUILD_STATIC_LIBS=ON -DBUILD_EXAMPLES=OFF -DBUILD_TESTING=OFF \
        -DCRYPTO_BACKEND=OpenSSL \
        -DOPENSSL_INCLUDE_DIR="${openssl_arch_dir}/include" \
        -DOPENSSL_CRYPTO_LIBRARY="${openssl_arch_dir}/lib/libcrypto.a" \
        -DOPENSSL_SSL_LIBRARY="${openssl_arch_dir}/lib/libssl.a" \
        -DENABLE_ZLIB_COMPRESSION=ON
    cmake --build "${bdir}/libssh2" --target install

    local autotools_env=(
        CC="${cc_path}"
        CFLAGS="${min_flag} -isysroot ${sdk_path} -arch ${arch} -Os -DNDEBUG"
        CPPFLAGS="-isysroot ${sdk_path} -arch ${arch} -I${deps}/include -I${openssl_arch_dir}/include"
        LDFLAGS="-arch ${arch} -isysroot ${sdk_path} -L${deps}/lib -L${openssl_arch_dir}/lib -liconv"
        PKG_CONFIG_PATH="${deps}/lib/pkgconfig:${openssl_arch_dir}/lib/pkgconfig"
    )

    # libidn2 (IDN；使用其自带的 libunistring 子集，避免额外依赖)
    mkdir -p "${bdir}/libidn2"
    ( cd "${bdir}/libidn2" && \
      env "${autotools_env[@]}" "${LIBIDN2_SOURCE}/configure" \
        --host="${host_triplet}" --prefix="${deps}" \
        --disable-shared --enable-static --disable-nls --disable-doc \
        --with-included-libunistring )
    make -C "${bdir}/libidn2" -j"$(sysctl -n hw.logicalcpu_max)"
    make -C "${bdir}/libidn2" install

    # libpsl (PSL；内置 PSL 数据，关闭 runtime IDNA 以避免额外系统依赖)
    mkdir -p "${bdir}/libpsl"
    ( cd "${bdir}/libpsl" && \
      env "${autotools_env[@]}" "${LIBPSL_SOURCE}/configure" \
        --host="${host_triplet}" --prefix="${deps}" \
        --disable-shared --enable-static --enable-builtin --disable-runtime \
        --disable-gtk-doc --disable-man )
    make -C "${bdir}/libpsl" -j"$(sysctl -n hw.logicalcpu_max)"
    make -C "${bdir}/libpsl" install

    # nghttp3 (HTTP/3)
    mkdir -p "${bdir}/nghttp3"
    ( cd "${bdir}/nghttp3" && \
      env "${autotools_env[@]}" "${NGHTTP3_SOURCE}/configure" \
        --host="${host_triplet}" --prefix="${deps}" \
        --disable-shared --enable-static --enable-lib-only )
    make -C "${bdir}/nghttp3" -j"$(sysctl -n hw.logicalcpu_max)"
    make -C "${bdir}/nghttp3" install

    # ngtcp2 (HTTP/3；使用 OpenSSL QUIC API)
    mkdir -p "${bdir}/ngtcp2"
    ( cd "${bdir}/ngtcp2" && \
      env "${autotools_env[@]}" "${NGTCP2_SOURCE}/configure" \
        --host="${host_triplet}" --prefix="${deps}" \
        --disable-shared --enable-static --enable-lib-only \
        --with-openssl="${openssl_arch_dir}" --with-nghttp3="${deps}" )
    make -C "${bdir}/ngtcp2" -j"$(sysctl -n hw.logicalcpu_max)"
    make -C "${bdir}/ngtcp2" install

    printf '%s' "${DEPS_STAMP}" > "${stamp}"
    echo "---> 依赖库编译完成 [${target_id}]"
}

# ================= 3. 编译各架构 libcurl =================
compile_libcurl_single_arch() {
    local target_id=$1
    local arch=$2
    local sysroot=$3
    local min_flag=$4

    # 复用 OpenSSL 预编译产物，避免在 curl 框架里重复打包 OpenSSL
    local openssl_arch_dir="${OPENSSL_BUILD_DIR}/build/install_${target_id}"
    if [ ! -d "${openssl_arch_dir}" ]; then
        echo "Error: 找不到 OpenSSL 针对架构 [${target_id}] 的产物目录: ${openssl_arch_dir}"
        exit 1
    fi

    # 合并进 libcurl.a 的静态依赖
    local deps="${DEPS_DIR}/${target_id}"
    if [ ! -d "${deps}" ]; then
        echo "Error: 找不到架构 [${target_id}] 的依赖产物目录: ${deps}"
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

    # Apple GSS Framework（Kerberos / SPNEGO / Negotiate）
    local gss_cppflags="" gss_args=()
    if [ -d "${sdk_path}/System/Library/Frameworks/GSS.framework/Headers" ]; then
        mkdir -p "${bdir}/gss-shim"
        ln -sfn "${sdk_path}/System/Library/Frameworks/GSS.framework/Headers" "${bdir}/gss-shim/GSS"
        gss_cppflags="-I${bdir}/gss-shim"
        gss_args=(--enable-gssapi-apple)
    else
        gss_args=(--without-gssapi)
    fi

    rm -rf "${bdir}" "${install_dir}"
    mkdir -p "${bdir}" "${install_dir}"

    echo "---> 编译并安装 libcurl [Release] [${target_id}]..."

    pushd "${bdir}" > /dev/null

    # AC_EGREP_CPP/头文件探测只读取 CPPFLAGS，必须把 SDK isysroot 也带上，
    # 否则在新版 Xcode（无 /usr/include）下会误判 socket 等系统函数不可用
    CC="${cc_path}" \
    CFLAGS="${min_flag} -isysroot ${sdk_path} -arch ${arch} -Os -pipe -DNDEBUG" \
    CPPFLAGS="${gss_cppflags} -I${openssl_arch_dir}/include -I${deps}/include -isysroot ${sdk_path} -arch ${arch}" \
    LDFLAGS="-arch ${arch} -isysroot ${sdk_path} -L${openssl_arch_dir}/lib -L${deps}/lib -liconv" \
    PKG_CONFIG_PATH="${deps}/lib/pkgconfig:${openssl_arch_dir}/lib/pkgconfig" \
    "${CURL_SOURCE_TREE}/configure" \
        --host="${host_triplet}" \
        --prefix="${install_dir}" \
        --disable-shared \
        --enable-static \
        --with-openssl="${openssl_arch_dir}" \
        --with-brotli="${deps}" \
        --with-zstd="${deps}" \
        --with-libpsl="${deps}" \
        --with-libidn2="${deps}" \
        --with-nghttp2="${deps}" \
        --with-nghttp3="${deps}" \
        --with-ngtcp2="${deps}" \
        --with-libssh2="${deps}" \
        --enable-ech \
        --enable-httpsrr \
        --enable-websockets \
        --enable-proxy-http3 \
        --enable-ssls-export \
        --enable-httpsig \
        "${gss_args[@]}" \
        --without-libgsasl \
        --disable-ldap \
        --disable-ldaps

    make -j"$(sysctl -n hw.logicalcpu_max)"
    make install

    popd > /dev/null

    # 把所有可选依赖合并进 libcurl.a，使用方仍只需链接 curl + OpenSSL + z
    local target_out="${BUILD_DIR}/packaged_${target_id}"
    mkdir -p "${target_out}"
    libtool -static -o "${target_out}/libcurl.a" \
        "${install_dir}/lib/libcurl.a" \
        "${deps}/lib/libbrotlicommon.a" \
        "${deps}/lib/libbrotlidec.a" \
        "${deps}/lib/libzstd.a" \
        "${deps}/lib/libnghttp2.a" \
        "${deps}/lib/libnghttp3.a" \
        "${deps}/lib/libngtcp2.a" \
        "${deps}/lib/libngtcp2_crypto_ossl.a" \
        "${deps}/lib/libidn2.a" \
        "${deps}/lib/libpsl.a" \
        "${deps}/lib/libssh2.a"
}

echo "==> [2/4] 构建各架构依赖库..."
compile_deps_single_arch "macos-arm64" "arm64" "macosx" "-mmacosx-version-min=${MACOS_TARGET}"
compile_deps_single_arch "macos-x86_64" "x86_64" "macosx" "-mmacosx-version-min=${MACOS_TARGET}"
compile_deps_single_arch "ios-arm64" "arm64" "iphoneos" "-miphoneos-version-min=${IOS_TARGET}"
compile_deps_single_arch "ios-sim-arm64" "arm64" "iphonesimulator" "-mios-simulator-version-min=${IOS_TARGET}"

echo "==> [3/4] 编译各架构 libcurl..."
compile_libcurl_single_arch "macos-arm64" "arm64" "macosx" "-mmacosx-version-min=${MACOS_TARGET}"
compile_libcurl_single_arch "macos-x86_64" "x86_64" "macosx" "-mmacosx-version-min=${MACOS_TARGET}"
compile_libcurl_single_arch "ios-arm64" "arm64" "iphoneos" "-miphoneos-version-min=${IOS_TARGET}"
compile_libcurl_single_arch "ios-sim-arm64" "arm64" "iphonesimulator" "-mios-simulator-version-min=${IOS_TARGET}"

# ================= 4. 合并静态库、Headers 及最终 XCFramework =================
echo "==> [4/4] 打包生成 curl.xcframework..."

mkdir -p "${BUILD_DIR}/packaged_macos" \
         "${BUILD_DIR}/packaged_ios" \
         "${BUILD_DIR}/packaged_ios-simulator"

lipo -create \
    "${BUILD_DIR}/packaged_macos-arm64/libcurl.a" \
    "${BUILD_DIR}/packaged_macos-x86_64/libcurl.a" \
    -output "${BUILD_DIR}/packaged_macos/libcurl.a"

cp "${BUILD_DIR}/packaged_ios-arm64/libcurl.a" \
   "${BUILD_DIR}/packaged_ios/libcurl.a"
cp "${BUILD_DIR}/packaged_ios-sim-arm64/libcurl.a" \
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
echo "curl 支持的特性:"
"${BUILD_DIR}/install_macos-arm64/bin/curl-config" --features | sort
