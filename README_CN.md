# FoxTerm XCFramework 构建系统

[English](README.md) | [中文文档](README_CN.md)

自动化编译 OpenSSL / libssh / libvncserver / libssh2 / libgit2 / curl / hermes / llama.cpp 为 Apple 平台 XCFramework — 每日自动检测依赖版本更新并推送到目标仓库。

> 本库为 [FoxTerm](https://foxterm.app/) APP 专用核心组件，欢迎下载使用：[https://foxterm.app/](https://foxterm.app/)

[![Build XCFrameworks](https://github.com/foxterm/xcframework_build/actions/workflows/build-xcframeworks.yml/badge.svg)](https://github.com/foxterm/xcframework_build/actions/workflows/build-xcframeworks.yml)
[![Check Dependency Updates](https://github.com/foxterm/xcframework_build/actions/workflows/check-versions.yml/badge.svg)](https://github.com/foxterm/xcframework_build/actions/workflows/check-versions.yml)
[![Platform](https://img.shields.io/badge/platform-iOS%2017%2B%20%7C%20macOS%2014%2B-blue)]()

---

## 架构概览

```mermaid
graph LR
    A["🔍 每日检查\n版本更新"] -->|新版本| B["⚙️ macOS 15\n构建"]
    B --> C["🚀 推送到\n目标仓库"]

    A -.->|API| A1["OpenSSL · GitLab · GitHub · curl.se"]
    B -.->|产物| B1["OpenSSL · CSSH · VNC · libssh2 · Curl · libgit2 · Hermes · Llama"]
    C -.->|目标| C1["foxterm/OpenSSL · SSH · VNC · libssh2 · curl · libgit2 · hermes · Llama"]

    style A fill:#e8f5e9,stroke:#4caf50,color:#1b5e20
    style B fill:#e3f2fd,stroke:#2196f3,color:#0d47a1
    style C fill:#fff3e0,stroke:#ff9800,color:#e65100
```
## 编译产物

| XCFramework | 源库 | 架构支持 | 输出位置 |
|-------------|------|----------|----------|
| `OpenSSL.xcframework` | [openssl/openssl](https://github.com/openssl/openssl) | macOS arm64/x86_64, iOS arm64, Simulator arm64 | [foxterm/OpenSSL](https://github.com/foxterm/OpenSSL) |
| `libssh.xcframework` | [libssh/libssh](https://gitlab.com/libssh/libssh-mirror) | macOS arm64/x86_64, iOS arm64, Simulator arm64 | [foxterm/SSH](https://github.com/foxterm/SSH) |
| `libvncclient.xcframework` | [LibVNC/libvncserver](https://github.com/LibVNC/libvncserver) | macOS arm64/x86_64, iOS arm64, Simulator arm64 | [foxterm/VNC](https://github.com/foxterm/VNC) |
| `curl.xcframework` | [curl/curl](https://github.com/curl/curl) | macOS arm64/x86_64, iOS arm64, Simulator arm64 | [foxterm/curl](https://github.com/foxterm/curl) |
| `libssh2.xcframework` | [libssh2/libssh2](https://github.com/libssh2/libssh2) | macOS arm64/x86_64, iOS arm64, Simulator arm64 | [foxterm/libssh2](https://github.com/foxterm/libssh2) |
| `libgit2.xcframework` | [libgit2/libgit2](https://github.com/libgit2/libgit2) | macOS arm64/x86_64, iOS arm64, Simulator arm64 | [foxterm/libgit2](https://github.com/foxterm/libgit2) |
| `hermes.xcframework` | [meta/hermes](https://github.com/meta/hermes) | macOS arm64/x86_64, iOS arm64, Simulator arm64 | [foxterm/hermes](https://github.com/foxterm/hermes) |
| `llama.xcframework` | [ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp) | macOS arm64/x86_64, iOS arm64, Simulator arm64 | [foxterm/Llama](https://github.com/foxterm/Llama) |

## 核心特性

### 极致体积优化

OpenSSL 编译采用激进的裁剪策略，仅保留 FoxTerm 实际使用的 API：

```bash
# 保留: AES, DES, ChaCha20, RSA, ECDSA, Ed25519, ECDH, X25519, SHA-1/2, MD4, TLS/SSL, X509
# 裁剪: 30+ 不需要的算法和模块

# 编译优化: -Oz (最小体积) + strip -x (剥离本地符号)
# 合并: libssl.a + libcrypto.a → libopenssl.a (单库)
```

### 自动化版本检测

每天 UTC 00:00 自动检查依赖更新：

| 依赖 | 检测方式 | 数据源 |
|------|----------|--------|
| OpenSSL | GitHub Tags API | `api.github.com/repos/openssl/openssl/tags` |
| libssh | GitLab Tags API | `gitlab.com/api/v4/projects/libssh%2Flibssh-mirror/repository/tags` |
| libvncserver | Commit SHA 对比 | `api.github.com/repos/LibVNC/libvncserver/commits/master` |
| curl | 官方版本信息 | `curl.se/info` |
| llama.cpp | GitHub Latest Release | `api.github.com/repos/ggml-org/llama.cpp/releases/latest` |
| libssh2 | GitHub Latest Release | `api.github.com/repos/libssh2/libssh2/releases/latest` |
| libgit2 | GitHub Latest Release | `api.github.com/repos/libgit2/libgit2/releases/latest` |
| Hermes | Commit SHA 对比 | `api.github.com/repos/meta/hermes/commits/static_h` |

发现新版本时自动：
1. 更新构建脚本中的版本号
2. 提交变更到仓库
3. 触发构建工作流

### 智能缓存

```mermaid
graph TD
    subgraph "GitHub Actions 缓存"
        O["OpenSSL 构建缓存\nKey: openssl-{version}-macos15-{script-hash}\n→ 脚本或版本变化时重新编译"]
        L["Llama 构建缓存\nKey: llama-{version}-macos15\n→ 版本不变时跳过编译，直接使用缓存"]
        S["源码缓存\nKey: {lib}-sources-{hash}\n→ 避免重复克隆/下载源码"]
    end

    style O fill:#e3f2fd,stroke:#2196f3,color:#0d47a1
    style L fill:#e3f2fd,stroke:#2196f3,color:#0d47a1
    style S fill:#e8f5e9,stroke:#4caf50,color:#1b5e20
```

## 构建流程

```
构建 XCFrameworks 工作流
│
├─▶ 安装依赖 (cmake, ninja, nasm, ...)
│
├─▶ 构建 OpenSSL
│   ├─ 恢复缓存 (基于版本)
│   ├─ 克隆源码 (如未缓存)
│   ├─ 配置 (4 个架构)
│   ├─ 使用 -Oz 优化编译
│   ├─ 合并 libssl + libcrypto
│   └─ 保存缓存
│
├─▶ 构建 libssh2
│   ├─ 链接 OpenSSL 产物
│   ├─ 编译 (4 个架构)
│   └─ 打包 xcframework
│
├─▶ 构建 CSSH (libssh)
│   ├─ 链接 OpenSSL 产物
│   ├─ 编译 (4 个架构)
│   └─ 打包 xcframework
│
├─▶ 构建 VNC (libvncserver)
│   ├─ 构建依赖 (libjpeg-turbo, libpng, lzo)
│   ├─ 链接 OpenSSL 产物
│   ├─ 编译 (4 个架构)
│   └─ 打包 xcframework
│
├─▶ 构建 Curl (libcurl)
│   ├─ 链接 OpenSSL + libssh2 产物 (不重复打包 OpenSSL / libssh2)
│   ├─ 编译 (4 个架构)
│   └─ 打包 xcframework
│
├─▶ 构建 libgit2
│   ├─ 链接 OpenSSL + libssh2 产物
│   ├─ 编译 (4 个架构)
│   └─ 打包 xcframework
│
├─▶ 构建 Hermes
│   ├─ 构建宿主 hermesc
│   ├─ 静态编译 hermesvm_a + JSI + Boost.Context + Node-API (4 个架构)
│   └─ 打包 xcframework
│
├─▶ 构建 Llama (llama.cpp)
│   └─ 直接运行官方 build-xcframework.sh (ios-sim ios-device macos) → llama.xcframework
│
└─▶ 推送到目标仓库
    ├─ foxterm/OpenSSL ← OpenSSL.xcframework
    ├─ foxterm/SSH ← libssh.xcframework
    ├─ foxterm/VNC ← libvncclient.xcframework
    ├─ foxterm/libssh2 ← libssh2.xcframework
    ├─ foxterm/curl ← curl.xcframework
    ├─ foxterm/libgit2 ← libgit2.xcframework
    ├─ foxterm/hermes ← hermes.xcframework
    └─ foxterm/Llama ← llama.xcframework
```

## 手动触发构建

### 构建全部

```bash
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=all
```

### 仅构建特定库

```bash
# 仅 OpenSSL
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=openssl

# OpenSSL + CSSH
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=openssl+cssh

# 仅 VNC (OpenSSL 缓存缺失时会自动构建)
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=vnc

# 仅 Curl (OpenSSL / libssh2 缓存缺失时会自动构建)
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=curl

# OpenSSL + Curl
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=openssl+curl

# 仅 libssh2 (OpenSSL 缓存缺失时会自动构建)
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=libssh2

# 仅 libgit2 (OpenSSL / libssh2 缓存缺失时会自动构建)
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=libgit2

# 仅 Hermes
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=hermes

# 仅 Llama (独立构建，无需 OpenSSL)
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=llama
```

## 本地构建

### 前置要求

```bash
# macOS
brew install cmake ninja libtool autoconf automake nasm pkg-config

# Xcode 命令行工具
xcode-select --install
```

### 编译 OpenSSL

```bash
cd OpenSSL
bash build_xcframework.sh
```

### 编译 CSSH (libssh)

```bash
cd CSSH
# 确保 OpenSSL 已编译到 ../openssl_xcframework_build/
bash build_xcframework.sh
```

### 编译 VNC (libvncserver)

```bash
cd VNC
# 确保 OpenSSL 已编译到 ../openssl_xcframework_build/
bash build_xcframework.sh
```

### 编译 libssh2

```bash
cd LibSSH2
# 确保 OpenSSL 已编译到 ../OpenSSL/openssl_xcframework_build/
bash build_xcframework.sh
```

### 编译 Curl (libcurl)

```bash
cd Curl
# 确保 OpenSSL 和 libssh2 已编译
bash build_xcframework.sh
```

### 编译 libgit2

```bash
cd LibGit2
# 确保 OpenSSL 和 libssh2 已编译
bash build_xcframework.sh
```

### 编译 Hermes

```bash
cd Hermes
bash build_xcframework.sh
```

### 编译 Llama (llama.cpp)

本仓库不维护 llama.cpp 构建脚本，**直接使用官方 build-xcframework.sh**：

```bash
# 1. 克隆 llama.cpp
git clone --depth 1 --branch v0.8.0 https://github.com/ggml-org/llama.cpp.git
cd llama.cpp

# 2. 官方脚本编译 (iOS 模拟器 / iOS 真机 / macOS)
./build-xcframework.sh ios-sim ios-device macos

# 3. 输出: build-apple/llama.xcframework
```

## 仓库结构

```
xcframework_build/
├── .github/
│   └── workflows/
│       ├── build-xcframeworks.yml    # 构建工作流
│       └── check-versions.yml        # 版本检测工作流
├── OpenSSL/
│   ├── build_xcframework.sh          # OpenSSL 构建脚本
│   └── openssl_xcframework_build/    # 构建产物 (gitignored)
├── CSSH/
│   ├── build_xcframework.sh          # libssh 构建脚本
│   └── xcframework_build/            # 构建产物 (gitignored)
├── VNC/
│   ├── build_xcframework.sh          # libvncserver 构建脚本
│   └── xcframework_build/            # 构建产物 (gitignored)
├── Curl/
│   ├── build_xcframework.sh          # curl 构建脚本
│   └── xcframework_build/            # 构建产物 (gitignored)
├── LibSSH2/
│   ├── build_xcframework.sh          # libssh2 构建脚本
│   └── xcframework_build/            # 构建产物 (gitignored)
├── LibGit2/
│   ├── build_xcframework.sh          # libgit2 构建脚本
│   └── xcframework_build/            # 构建产物 (gitignored)
├── Hermes/
│   ├── build_xcframework.sh          # Hermes 构建脚本
│   └── xcframework_build/            # 构建产物 (gitignored)
├── vnc_master_hash.txt               # libvncserver master 分支追踪
├── llama_version.txt                 # llama.cpp 版本追踪 (CI 维护)
├── hermes_commit_hash.txt            # meta/hermes static_h commit 追踪 (CI 维护)
├── README.md                         # 英文文档
└── README_CN.md                      # 中文文档
```

## 环境变量

构建脚本支持通过环境变量覆盖默认配置：

| 变量 | 说明 | 默认值 |
|------|------|--------|
| `OPENSSL_VERSION` | OpenSSL 版本标签 | `openssl-4.1.1` |
| `LIBSSH_VERSION` | libssh 版本号 | `0.12.2` |
| `CURL_VERSION` | curl 版本号 | `8.24.0` |
| `LIBSSH2_VERSION` | libssh2 版本号 | `1.11.1` |
| `LIBGIT2_VERSION` | libgit2 版本号 | `2.0.0` |
| `IOS_DEPLOYMENT_TARGET` | Hermes iOS 部署目标 | `17.0` |
| `MACOS_DEPLOYMENT_TARGET` | Hermes macOS 部署目标 | `14.0` |
| `BUILD_JOBS` | Hermes 并行编译任务数 | `sysctl hw.logicalcpu_max` |
| `OPENSSL_BUILD_DIR` | OpenSSL 产物路径 (CI 用) | 脚本相对路径 |
| `LIBSSH2_BUILD_DIR` | libssh2 产物路径 (CI 用) | 脚本相对路径 |

> 注：Llama 版本通过 `llama_version.txt` 追踪（CI 从 llama.cpp GitHub Latest Release 自动更新），无本地版本变量。
> Hermes 通过 `hermes_commit_hash.txt` 固定到 `static_h` 分支的 commit（CI 自动更新）。

示例：
```bash
OPENSSL_VERSION="openssl-4.0.0" bash OpenSSL/build_xcframework.sh
```

## Secrets 配置

| Secret | 说明 |
|--------|------|
| `GH_PAT` | GitHub Personal Access Token，用于跨仓库推送 xcframework |

PAT 需要 classic token 的 `repo` 权限，或 fine-grained token 对以下仓库的
`Contents: Read and write` 权限。每次运行开始时也会校验 token，过期或失效会提前报错，
而不是等构建完成才失败。注意 token 会过期：如果推送时报 `Invalid username or token`，
请重新生成 token 并更新 `GH_PAT` secret。用于推送构建产物到：
- `foxterm/OpenSSL`
- `foxterm/SSH`
- `foxterm/VNC`
- `foxterm/libssh2`
- `foxterm/curl`
- `foxterm/libgit2`
- `foxterm/hermes`
- `foxterm/Llama`

工作流会在 `foxterm/libssh2`、`foxterm/libgit2` 和 `foxterm/hermes` 不存在时自动创建仓库并生成 `Package.swift`，
因此 PAT 也需要创建仓库的权限（classic `repo` 权限，或 fine-grained 的 `Administration: Read and write`）。

## 技术细节

### 编译目标

| 平台 | 架构 | 最低版本 |
|------|------|----------|
| macOS | arm64, x86_64 | macOS 14.0 |
| iOS | arm64 | iOS 17.0 |
| iOS Simulator | arm64 | iOS 17.0 |

### OpenSSL 裁剪清单

<details>
<summary>点击展开完整裁剪列表</summary>

**禁用的协议:**
- SSL 3.0, TLS 1.0, TLS 1.1, DTLS

**禁用的加密算法:**
- ARIA, Camellia, CAST, IDEA, RC2, RC5, SEED, SM2, SM3, SM4, Whirlpool, BLAKE2, RMD160

**禁用的功能:**
- Compression, OCB, CT, PSK, SRP, SRTP, Scrypt, TS, CMS, GOST, KTLS, FIPS, SCTP

**为 curl 开启:**
- QUIC (HTTP/3) 与 ECH；保留 `dgram`，显式禁用 SCTP

**为 libgit2 开启:**
- 保留 MD4 以支持 NTLM 认证

**禁用的模块:**
- Engine, Dynamic modules, Filenames tracking, Async operations

</details>

### libvncserver 依赖

VNC 构建包含以下静态链接的依赖：
- libjpeg-turbo (无 SIMD)
- libpng
- LZO 2.10

### curl 构建方式

`Curl/build_xcframework.sh` 改自 [greatfire/curl-apple](https://github.com/greatfire/curl-apple/blob/main/build-apple.sh)：

- 下载 curl 官方发布包 `curl-<version>.tar.gz`
- 每个架构静态编译可选依赖：Brotli、zstd、nghttp2 (HTTP/2)、nghttp3 + ngtcp2 (HTTP/3，使用 OpenSSL QUIC API)、libidn2 (IDN，使用其自带的 libunistring)、libpsl (PSL)
- 每个架构以 `--with-openssl` 静态编译 libcurl，复用 `OpenSSL/openssl_xcframework_build` 中按架构的 OpenSSL 产物
- 开启 HTTP/2、HTTP/3、WebSockets、ECH、HTTPS RR、proxy-HTTP3、SSL 会话导出、HTTP Message Signatures（部分为实验特性），以及 Apple GSS Framework (Kerberos/SPNEGO)
- 上述可选静态依赖合并进 `libcurl.a`；OpenSSL 与 libssh2 是独立 xcframework，SCP/SFTP 支持需链接 `libssh2.xcframework`
- 输出 `curl.xcframework` (静态库切片 + `curl/` 头文件 + `module.modulemap`)；**不内嵌 OpenSSL**
- 使用方需链接 `curl`、`libssh2`、`OpenSSL`、`z`、`-liconv` 和 `-framework GSS`；macOS 切片还需 `CoreFoundation` / `CoreServices` / `SystemConfiguration`
- 未构建 LDAP/LDAPS、libgsasl 和 c-ares（DNS 使用内置 threaded resolver）；libpsl 使用内置 PSL 数据，未启用 runtime IDNA 转换；未启用 Apple SecTrust/AppleIDN（分别使用 OpenSSL 验证与 libidn2）

### libssh2 构建方式

`LibSSH2/build_xcframework.sh`：

- 下载 libssh2 官方发布包
- 每个架构静态编译 libssh2，链接按架构的 OpenSSL 产物，并使用系统 zlib 压缩
- 输出 `libssh2.xcframework` (静态库切片 + 头文件 + `module.modulemap`)；**不内嵌 OpenSSL**
- 使用方需链接 `libssh2`、`OpenSSL` 和 `z`
- CI 会自动创建 `foxterm/libssh2` 并生成 `Package.swift`

### libgit2 构建方式

`LibGit2/build_xcframework.sh`：

- 下载 libgit2 发布包 (`v<version>`)
- 每个架构静态编译 libgit2，使用 OpenSSL (HTTPS、SHA-256、NTLM 所需 MD4)、libssh2 (SSH)、系统 zlib、iconv/i18n 与 Apple GSS Framework (Negotiate)
- 输出 `libgit2.xcframework` (静态库切片 + 头文件 + `module.modulemap`)；**不内嵌 OpenSSL、libssh2**
- 使用方需链接 `libgit2`、`libssh2`、`OpenSSL`、`z`、`-liconv` 和 `-framework GSS`
- CI 会自动创建 `foxterm/libgit2` 并生成 `Package.swift`

### Hermes 构建方式

`Hermes/build_xcframework.sh` 从固定的 `static_h` commit 构建静态 Hermes
（commit 记录在 `hermes_commit_hash.txt`）：

- 先构建宿主机 `hermesc`，用于生成字节码
- 四个架构以 Release 静态编译，开启 Node-API
- 使用 FoxTerm/UChat 的 Release 编译参数：关闭 debugger、内存采样、Intl、测试套件、fuzzer 和 dSYM
- 默认开启 ES6 block scoping 与 TDZ 检查（`ES6BlockScoping` / `EnableTDZ`）；Hermes 上游默认关闭
- 附带 Hermes 内部头文件、LLVH/LLVH-C 以及生成的配置头文件，可直接 include `hermes/SynthTrace.h`、`llvh/Support/MemoryBuffer.h` 等
- 合并 `libhermesvm_a.a` + `libjsi.a` + `libboost_context.a` + `libhermesNapi.a` 为 `libhermes.a`
- 输出 `hermes.xcframework` (静态库切片 + Hermes/JSI/Node-API 头文件 + `module.modulemap`)；模块名为 `hermes`
- 使用方需链接 `hermes`、C++ 运行库 (`-lc++`) 和 `-framework CoreFoundation`（Intl 已关闭，不再需要 Foundation）
- CI 会自动创建 `foxterm/hermes` 并生成 `Package.swift`

### llama.cpp 构建方式

Llama 构建**直接运行官方 [build-xcframework.sh](https://github.com/ggml-org/llama.cpp/blob/master/build-xcframework.sh)**（本仓库不维护自定义构建脚本）：

```bash
./build-xcframework.sh ios-sim ios-device macos
```

官方脚本负责全部流程：
- 编译选项：CMake + Xcode Generator，`Release` 配置
- 后端：`GGML_METAL=ON`（Apple GPU）+ `GGML_BLAS=ON`（Accelerate）+ CPU 后端
- `GGML_METAL_EMBED_LIBRARY=ON`：将 `.metallib` 嵌入库中，消费方无需外部资源
- 合并 `libllama.a + libggml.a + libggml-base.a + libggml-cpu.a + libggml-metal.a + libggml-blas.a + libmtmd.a + libvendor-hash.a`
- 每平台产出动态 `llama.framework`，最终打包为 `build-apple/llama.xcframework`
- 版本：GitHub Latest Release tag（记录于 `llama_version.txt`，由 CI 自动检测）

## 许可证

构建脚本遵循 MIT 许可证。各依赖库遵循其各自的许可证：
- OpenSSL: [Apache License 2.0](https://github.com/openssl/openssl/blob/master/LICENSE.txt)
- libssh: [LGPL 2.1](https://gitlab.com/libssh/libssh-mirror/-/blob/master/COPYING)
- libvncserver: [GPL 2.0](https://github.com/LibVNC/libvncserver/blob/master/COPYING)
- curl: [curl License](https://github.com/curl/curl/blob/master/COPYING)
- libgit2: [GPL 2.0 with linking exception](https://github.com/libgit2/libgit2/blob/main/COPYING)
- llama.cpp: [MIT](https://github.com/ggml-org/llama.cpp/blob/master/LICENSE)
- Hermes: [MIT](https://github.com/meta/hermes/blob/main/LICENSE)
- Brotli: [MIT](https://github.com/google/brotli/blob/master/LICENSE)
- zstd: [BSD 3-Clause](https://github.com/facebook/zstd/blob/dev/LICENSE)
- nghttp2: [MIT](https://github.com/nghttp2/nghttp2/blob/master/COPYING)
- nghttp3 / ngtcp2: [MIT](https://github.com/ngtcp2/ngtcp2/blob/main/COPYING)
- libidn2 / libunistring: [LGPL 3.0](https://gitlab.com/libidn/libidn2/-/blob/master/COPYING.LESSER)
- libpsl: [MIT](https://github.com/rockdaboot/libpsl/blob/master/COPYING)
- libssh2: [BSD 3-Clause](https://github.com/libssh2/libssh2/blob/master/COPYING)
