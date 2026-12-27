#!/bin/bash

set -e

# ================= 配置区 =================
HERMES_REPO_URL="https://github.com/meta/hermes"
HERMES_DEFAULT_BRANCH="static_h"
MACOS_TARGET="${MACOS_DEPLOYMENT_TARGET:-14.0}"
IOS_TARGET="${IOS_DEPLOYMENT_TARGET:-17.0}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="${SCRIPT_DIR}/xcframework_build"
SOURCE_DIR="${WORK_DIR}/sources"
BUILD_DIR="${WORK_DIR}/build"
OUTPUT_DIR="${SCRIPT_DIR}/xcframework"
HERMES_COMMIT_FILE="${SCRIPT_DIR}/../hermes_commit_hash.txt"
BUILD_JOBS="${BUILD_JOBS:-$(sysctl -n hw.logicalcpu_max)}"
ES6_PATCH_VERSION="es6-defaults-v1"

# 对齐 FoxTerm/UChat build-hermes-apple.sh 的 Release 编译参数
COMMON_FLAGS=(
    -DCMAKE_BUILD_TYPE=Release
    -DHERMES_ENABLE_DEBUGGER=OFF
    -DHERMES_MEMORY_INSTRUMENTATION=OFF
    -DHERMES_ENABLE_INTL=OFF
    -DHERMES_ENABLE_LIBFUZZER=OFF
    -DHERMES_ENABLE_FUZZILLI=OFF
    -DHERMES_ENABLE_TEST_SUITE=OFF
    -DHERMES_BUILD_APPLE_DSYM=OFF
)

# 本机若只选中 CommandLineTools，则回退到 /Applications/Xcode.app
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d "/Applications/Xcode.app/Contents/Developer" ]; then
    if ! xcode-select -p 2>/dev/null | grep -q "Xcode"; then
        export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
    fi
fi

mkdir -p "${SOURCE_DIR}" "${BUILD_DIR}" "${OUTPUT_DIR}"

# 依赖检查
FOR_CMDS="cmake ninja python3 curl tar xcodebuild lipo libtool"
for cmd in $FOR_CMDS; do
    if ! command -v $cmd &> /dev/null; then
        echo "Error: $cmd 未安装，请先安装"
        exit 1
    fi
done

# 固定到仓库根目录的 commit；文件缺失时回退到默认分支
HERMES_REF=""
if [ -f "${HERMES_COMMIT_FILE}" ]; then
    HERMES_REF="$(tr -d '[:space:]' < "${HERMES_COMMIT_FILE}")"
fi
if [ -z "${HERMES_REF}" ]; then
    HERMES_REF="${HERMES_DEFAULT_BRANCH}"
fi
echo "Hermes ref: ${HERMES_REF}"

# ================= 1. 源码下载 =================
echo "==> [1/4] 下载 Hermes 源码..."

SOURCE_ARCHIVE="${SOURCE_DIR}/hermes-${HERMES_REF}.tar.gz"
SOURCE_TREE="${SOURCE_DIR}/hermes-${HERMES_REF}"

if [ ! -d "${SOURCE_TREE}" ]; then
    if [ ! -f "${SOURCE_ARCHIVE}" ]; then
        echo "正在下载 Hermes (${HERMES_REF})..."
        curl -fL "${HERMES_REPO_URL}/archive/${HERMES_REF}.tar.gz" -o "${SOURCE_ARCHIVE}"
    fi
    rm -rf "${SOURCE_TREE}"
    mkdir -p "${SOURCE_TREE}"
    tar -xzf "${SOURCE_ARCHIVE}" -C "${SOURCE_TREE}" --strip-components=1
fi

HERMES_RELEASE_VERSION="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' \
    "${SOURCE_TREE}/npm/hermes-compiler/package.json" 2>/dev/null || echo "1.0.0")"
echo "Hermes release version: ${HERMES_RELEASE_VERSION}"

# Hermes 上游默认关闭 ES6 block scoping 和 TDZ；这里在源码层打开默认值。
echo "==> [1.5/4] 启用 Hermes ES6 默认行为（block scoping + TDZ）..."
python3 - "${SOURCE_TREE}" <<'PY'
import os
import sys

root = sys.argv[1]
replacements = {
    "public/hermes/Public/RuntimeConfig.h": [
        (
            "F(constexpr, bool, ES6BlockScoping, false)",
            "F(constexpr, bool, ES6BlockScoping, true)",
        ),
        (
            "F(constexpr, bool, EnableTDZ, false)",
            "F(constexpr, bool, EnableTDZ, true)",
        ),
    ],
    "API/hermes/CompileJS.h": [
        (
            "bool enableES6BlockScoping{false};",
            "bool enableES6BlockScoping{true};",
        ),
    ],
    "include/hermes/BCGen/HBC/HBC.h": [
        (
            "bool enableES6BlockScoping{false};",
            "bool enableES6BlockScoping{true};",
        ),
        ("bool enableTDZ{false};", "bool enableTDZ{true};"),
    ],
    "include/hermes/Utils/CompilerRuntimeFlags.h": [
        (
            '''llvh::cl::opt<bool> ES6BlockScoping{\n      "Xes6-block-scoping",\n      llvh::cl::init(false),''',
            '''llvh::cl::opt<bool> ES6BlockScoping{\n      "Xes6-block-scoping",\n      llvh::cl::init(true),''',
        ),
    ],
    "include/hermes/AST/Context.h": [
        ("bool enableTDZ{false};", "bool enableTDZ{true};"),
    ],
    "lib/CompilerDriver/CompilerDriver.cpp": [
        (
            '''opt<bool> EnableTDZ(\n    "Xenable-tdz",\n    init(false),''',
            '''opt<bool> EnableTDZ(\n    "Xenable-tdz",\n    init(true),''',
        ),
    ],
    "tools/shermes/shermes.cpp": [
        (
            '''cl::opt<bool> EnableTDZ(\n    "Xenable-tdz",\n    cl::init(false),''',
            '''cl::opt<bool> EnableTDZ(\n    "Xenable-tdz",\n    cl::init(true),''',
        ),
    ],
}

for relative_path, pairs in replacements.items():
    path = os.path.join(root, relative_path)
    with open(path, "r", encoding="utf-8") as handle:
        text = handle.read()
    for old, new in pairs:
        if old in text:
            text = text.replace(old, new, 1)
        elif new not in text:
            raise SystemExit(
                f"ES6 defaults patch failed for {relative_path}: missing {old!r}"
            )
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text)

print("ES6 block scoping and TDZ defaults enabled")
PY

# ================= 2. 构建宿主 hermesc =================
HOST_BUILD_DIR="${BUILD_DIR}/host_hermesc_${HERMES_REF}"
HOST_FLAGS_STAMP="$(printf '%s\n' "${COMMON_FLAGS[@]}" "-DHERMES_ENABLE_TOOLS=ON" \
    "-DJSI_DIR=${SOURCE_TREE}/API/jsi" "-DHERMES_ES6_PATCH=${ES6_PATCH_VERSION}" \
    | shasum -a 256 | awk '{print $1}')"

if [ ! -x "${HOST_BUILD_DIR}/bin/hermesc" ] \
    || [ ! -f "${HOST_BUILD_DIR}/ImportHostCompilers.cmake" ] \
    || [ "$(cat "${HOST_BUILD_DIR}/.host-flags" 2>/dev/null)" != "${HOST_FLAGS_STAMP}" ]; then
    echo "==> [2/4] 构建宿主 hermesc..."
    rm -rf "${HOST_BUILD_DIR}"
    mkdir -p "${HOST_BUILD_DIR}"
    cmake -S "${SOURCE_TREE}" -B "${HOST_BUILD_DIR}" -G Ninja \
        "${COMMON_FLAGS[@]}" \
        -DHERMES_ENABLE_TOOLS=ON \
        -DJSI_DIR="${SOURCE_TREE}/API/jsi"
    cmake --build "${HOST_BUILD_DIR}" --target hermesc -j"${BUILD_JOBS}"
    printf '%s\n' "${HOST_FLAGS_STAMP}" > "${HOST_BUILD_DIR}/.host-flags"
else
    echo "==> [2/4] 复用已构建的宿主 hermesc"
fi

# ================= 3. 编译各架构静态 Hermes =================
compile_hermes_single_arch() {
    local target_id=$1
    local arch=$2
    local platform=$3
    local deployment_target=$4

    local bdir="${BUILD_DIR}/hermes_${target_id}"
    local target_out="${BUILD_DIR}/packaged_${target_id}"

    rm -rf "${bdir}" "${target_out}"
    mkdir -p "${bdir}" "${target_out}"

    echo "---> 编译 Hermes [Release] [${target_id}]..."

    # 参考脚本动态 framework 流程使用 HERMES_BUILD_APPLE_FRAMEWORK=ON + install/strip；
    # 本仓库发布静态 libhermes.a，因此这里显式关闭 framework，其余 Release 参数保持一致。
    # static_h 的 Node-API 测试会引用 hermes 工具目标，NAPI 开启时 tools 也需开启；
    # 实际只构建 hermesvm_a/jsi/boost_context/hermesNapi 这些库目标。
    cmake -S "${SOURCE_TREE}" -B "${bdir}" -G Ninja \
        "${COMMON_FLAGS[@]}" \
        -DHERMES_APPLE_TARGET_PLATFORM:STRING="${platform}" \
        -DCMAKE_OSX_ARCHITECTURES:STRING="${arch}" \
        -DCMAKE_OSX_DEPLOYMENT_TARGET:STRING="${deployment_target}" \
        -DHERMES_ENABLE_BITCODE=OFF \
        -DHERMES_ENABLE_TOOLS=ON \
        -DHERMES_ENABLE_NAPI=ON \
        -DHERMES_BUILD_APPLE_FRAMEWORK:BOOLEAN=false \
        -DHERMES_BUILD_SHARED_JSI:BOOLEAN=false \
        -DIMPORT_HOST_COMPILERS:PATH="${HOST_BUILD_DIR}/ImportHostCompilers.cmake" \
        -DJSI_DIR="${SOURCE_TREE}/API/jsi" \
        -DHERMES_RELEASE_VERSION:STRING="${HERMES_RELEASE_VERSION}"

    cmake --build "${bdir}" \
        --target hermesvm_a jsi boost_context hermesNapi \
        -j"${BUILD_JOBS}"

    local boost_context_lib
    boost_context_lib="$(find "${bdir}/external/boost" \
        -path '*/libs/context/libboost_context.a' -print -quit)"
    if [ -z "${boost_context_lib}" ] || [ ! -f "${boost_context_lib}" ]; then
        echo "Error: 找不到 boost_context 静态库"
        exit 1
    fi

    # 合并引擎 / JSI / Boost.Context / Node-API，对外只暴露一个静态库
    libtool -static -o "${target_out}/libhermes.a" \
        "${bdir}/lib/libhermesvm_a.a" \
        "${bdir}/jsi/libjsi.a" \
        "${boost_context_lib}" \
        "${bdir}/API/napi/libhermesNapi.a"
}

echo "==> [3/4] 编译各架构 Hermes..."
compile_hermes_single_arch "macos-arm64" "arm64" "macosx" "${MACOS_TARGET}"
compile_hermes_single_arch "macos-x86_64" "x86_64" "macosx" "${MACOS_TARGET}"
compile_hermes_single_arch "ios-arm64" "arm64" "iphoneos" "${IOS_TARGET}"
compile_hermes_single_arch "ios-sim-arm64" "arm64" "iphonesimulator" "${IOS_TARGET}"

# ================= 4. 打包生成 hermes.xcframework =================
echo "==> [4/4] 打包生成 hermes.xcframework..."

mkdir -p "${BUILD_DIR}/packaged_macos" \
         "${BUILD_DIR}/packaged_ios" \
         "${BUILD_DIR}/packaged_ios-simulator"

lipo -create \
    "${BUILD_DIR}/packaged_macos-arm64/libhermes.a" \
    "${BUILD_DIR}/packaged_macos-x86_64/libhermes.a" \
    -output "${BUILD_DIR}/packaged_macos/libhermes.a"

cp "${BUILD_DIR}/packaged_ios-arm64/libhermes.a" \
   "${BUILD_DIR}/packaged_ios/libhermes.a"
cp "${BUILD_DIR}/packaged_ios-sim-arm64/libhermes.a" \
   "${BUILD_DIR}/packaged_ios-simulator/libhermes.a"

prepare_headers() {
    local platform_name=$1
    local sample_target_id=$2
    local target_headers_dir="${BUILD_DIR}/Headers_${platform_name}"
    local sample_build_dir="${BUILD_DIR}/hermes_${sample_target_id}"

    rm -rf "${target_headers_dir}"
    mkdir -p "${target_headers_dir}/hermes" \
             "${target_headers_dir}/jsi"

    # Hermes 内部头文件（ADT / Support / VM 等），供 API 头文件直接 include
    cp -R "${SOURCE_TREE}/include/hermes/." "${target_headers_dir}/hermes/"

    # Hermes C++ API + JSI 头文件
    mkdir -p "${target_headers_dir}/hermes/Public" \
             "${target_headers_dir}/hermes/cdp"
    cp "${SOURCE_TREE}/public/hermes/Public/"*.h "${target_headers_dir}/hermes/Public/"
    cp "${SOURCE_TREE}/API/hermes/"*.h "${target_headers_dir}/hermes/"
    cp "${SOURCE_TREE}/API/hermes/cdp/"*.h "${target_headers_dir}/hermes/cdp/"
    cp "${SOURCE_TREE}/API/jsi/jsi/"*.h "${target_headers_dir}/jsi/"

    # Hermes / LLVH 头文件依赖 llvh、llvh-c 以及各平台生成的配置头
    cp -R "${SOURCE_TREE}/external/llvh/include/." "${target_headers_dir}/"
    cp "${sample_build_dir}/external/llvh/include/llvh/Config/"*.h \
       "${target_headers_dir}/llvh/Config/"
    cp "${sample_build_dir}/lib/config/libhermesvm-config.h" \
       "${target_headers_dir}/libhermesvm-config.h"

    # module.modulemap 放在模块头文件目录内（与 CSSH 一致），供 Swift / Clang 模块查找
    cat << 'EOF' > "${target_headers_dir}/hermes/module.modulemap"
module hermes {
    header "hermes.h"
    export *
    requires cplusplus
}
EOF
}

prepare_headers "macos" "macos-arm64"
prepare_headers "ios" "ios-arm64"
prepare_headers "ios-simulator" "ios-sim-arm64"

rm -rf "${OUTPUT_DIR}/hermes.xcframework"

xcodebuild -create-xcframework \
    -library "${BUILD_DIR}/packaged_macos/libhermes.a" -headers "${BUILD_DIR}/Headers_macos" \
    -library "${BUILD_DIR}/packaged_ios/libhermes.a" -headers "${BUILD_DIR}/Headers_ios" \
    -library "${BUILD_DIR}/packaged_ios-simulator/libhermes.a" -headers "${BUILD_DIR}/Headers_ios-simulator" \
    -output "${OUTPUT_DIR}/hermes.xcframework"

echo "=========================================="
echo "完成！已成功构建 Release 版 hermes.xcframework"
echo "Hermes ref: ${HERMES_REF}"
echo "输出文件: ${OUTPUT_DIR}/hermes.xcframework"
echo "=========================================="
