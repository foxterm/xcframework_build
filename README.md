# FoxTerm XCFramework Build System

[English](README.md) | [中文文档](README_CN.md)

Automated compilation of OpenSSL / libssh / libvncserver / libssh2 / libgit2 / curl / hermes / llama.cpp into Apple platform XCFrameworks — with daily dependency version checks and auto-push to target repositories.

> This library is a dedicated core component for the [FoxTerm](https://foxterm.app/) app. Download it here: [https://foxterm.app/](https://foxterm.app/)

[![Build XCFrameworks](https://github.com/foxterm/xcframework_build/actions/workflows/build-xcframeworks.yml/badge.svg)](https://github.com/foxterm/xcframework_build/actions/workflows/build-xcframeworks.yml)
[![Check Dependency Updates](https://github.com/foxterm/xcframework_build/actions/workflows/check-versions.yml/badge.svg)](https://github.com/foxterm/xcframework_build/actions/workflows/check-versions.yml)
[![Platform](https://img.shields.io/badge/platform-iOS%2017%2B%20%7C%20macOS%2014%2B-blue)]()

---

## Architecture Overview

```mermaid
graph LR
    A["🔍 Check Daily\nVersion Update"] -->|new version| B["⚙️ Build on\nmacOS 15 Runner"]
    B --> C["🚀 Push to\nRepositories"]

    A -.->|APIs| A1["OpenSSL · GitLab · GitHub · curl.se"]
    B -.->|Artifacts| B1["OpenSSL · CSSH · VNC · libssh2 · Curl · libgit2 · Hermes · Llama"]
    C -.->|Targets| C1["foxterm/OpenSSL · SSH · VNC · libssh2 · curl · libgit2 · hermes · Llama"]

    style A fill:#e8f5e9,stroke:#4caf50,color:#1b5e20
    style B fill:#e3f2fd,stroke:#2196f3,color:#0d47a1
    style C fill:#fff3e0,stroke:#ff9800,color:#e65100
```

## Build Artifacts

| XCFramework | Source Library | Architecture Support | Output Location |
|-------------|----------------|---------------------|-----------------|
| `OpenSSL.xcframework` | [openssl/openssl](https://github.com/openssl/openssl) | macOS arm64/x86_64, iOS arm64, Simulator arm64 | [foxterm/OpenSSL](https://github.com/foxterm/OpenSSL) |
| `libssh.xcframework` | [libssh/libssh](https://gitlab.com/libssh/libssh-mirror) | macOS arm64/x86_64, iOS arm64, Simulator arm64 | [foxterm/SSH](https://github.com/foxterm/SSH) |
| `libvncclient.xcframework` | [LibVNC/libvncserver](https://github.com/LibVNC/libvncserver) | macOS arm64/x86_64, iOS arm64, Simulator arm64 | [foxterm/VNC](https://github.com/foxterm/VNC) |
| `curl.xcframework` | [curl/curl](https://github.com/curl/curl) | macOS arm64/x86_64, iOS arm64, Simulator arm64 | [foxterm/curl](https://github.com/foxterm/curl) |
| `libssh2.xcframework` | [libssh2/libssh2](https://github.com/libssh2/libssh2) | macOS arm64/x86_64, iOS arm64, Simulator arm64 | [foxterm/libssh2](https://github.com/foxterm/libssh2) |
| `libgit2.xcframework` | [libgit2/libgit2](https://github.com/libgit2/libgit2) | macOS arm64/x86_64, iOS arm64, Simulator arm64 | [foxterm/libgit2](https://github.com/foxterm/libgit2) |
| `hermes.xcframework` | [meta/hermes](https://github.com/meta/hermes) | macOS arm64/x86_64, iOS arm64, Simulator arm64 | [foxterm/hermes](https://github.com/foxterm/hermes) |
| `llama.xcframework` | [ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp) | macOS arm64/x86_64, iOS arm64, Simulator arm64 | [foxterm/Llama](https://github.com/foxterm/Llama) |

## Core Features

### Extreme Size Optimization

OpenSSL compilation uses aggressive trimming strategy, keeping only APIs actually used by FoxTerm:

```bash
# Kept: AES, DES, ChaCha20, RSA, ECDSA, Ed25519, ECDH, X25519, SHA-1/2, MD4, TLS/SSL, X509
# Trimmed: 30+ unnecessary algorithms and modules

# Compilation optimization: -Oz (minimum size) + strip -x (strip local symbols)
# Merge: libssl.a + libcrypto.a → libopenssl.a (single library)
```

### Automated Version Detection

Automatically checks for dependency updates daily at UTC 00:00:

| Dependency | Detection Method | Data Source |
|------------|------------------|-------------|
| OpenSSL | GitHub Tags API | `api.github.com/repos/openssl/openssl/tags` |
| libssh | GitLab Tags API | `gitlab.com/api/v4/projects/libssh%2Flibssh-mirror/repository/tags` |
| libvncserver | Commit SHA Comparison | `api.github.com/repos/LibVNC/libvncserver/commits/master` |
| curl | Official version feed | `curl.se/info` |
| llama.cpp | GitHub Latest Release | `api.github.com/repos/ggml-org/llama.cpp/releases/latest` |
| libssh2 | GitHub Latest Release | `api.github.com/repos/libssh2/libssh2/releases/latest` |
| libgit2 | GitHub Latest Release | `api.github.com/repos/libgit2/libgit2/releases/latest` |
| Hermes | Commit SHA comparison | `api.github.com/repos/meta/hermes/commits/static_h` |

When new versions are detected, automatically:
1. Updates version numbers in build scripts
2. Commits changes to repository
3. Triggers build workflow

### Smart Caching

```mermaid
graph TD
    subgraph "GitHub Actions Cache"
        O["OpenSSL Build Cache\nKey: openssl-{version}-macos15-{script-hash}\n→ Skip compilation while version and build script are unchanged"]
        L["Llama Build Cache\nKey: llama-{version}-macos15\n→ Skip compilation when version unchanged"]
        S["Source Code Cache\nKey: {lib}-sources-{hash}\n→ Avoid repeated cloning/downloading"]
    end

    style O fill:#e3f2fd,stroke:#2196f3,color:#0d47a1
    style L fill:#e3f2fd,stroke:#2196f3,color:#0d47a1
    style S fill:#e8f5e9,stroke:#4caf50,color:#1b5e20
```

## Build Pipeline

```
Build XCFrameworks Workflow
│
├─▶ Install Dependencies (cmake, ninja, nasm, ...)
│
├─▶ Build OpenSSL
│   ├─ Restore cache (version-based)
│   ├─ Clone source (if not cached)
│   ├─ Configure (4 architectures)
│   ├─ Compile with -Oz optimization
│   ├─ Merge libssl + libcrypto
│   └─ Save cache
│
├─▶ Build libssh2
│   ├─ Link against OpenSSL artifacts
│   ├─ Compile (4 architectures)
│   └─ Package xcframework
│
├─▶ Build CSSH (libssh)
│   ├─ Link against OpenSSL artifacts
│   ├─ Compile (4 architectures)
│   └─ Package xcframework
│
├─▶ Build VNC (libvncserver)
│   ├─ Build dependencies (libjpeg-turbo, libpng, lzo)
│   ├─ Link against OpenSSL artifacts
│   ├─ Compile (4 architectures)
│   └─ Package xcframework
│
├─▶ Build Curl (libcurl)
│   ├─ Link against OpenSSL + libssh2 artifacts (no bundled OpenSSL / libssh2)
│   ├─ Compile (4 architectures)
│   └─ Package xcframework
│
├─▶ Build libgit2
│   ├─ Link against OpenSSL + libssh2 artifacts
│   ├─ Compile (4 architectures)
│   └─ Package xcframework
│
├─▶ Build Hermes
│   ├─ Build host hermesc
│   ├─ Compile static hermesvm_a + JSI + Boost.Context + Node-API (4 architectures)
│   └─ Package xcframework
│
├─▶ Build Llama (llama.cpp)
│   └─ Run official build-xcframework.sh (ios-sim ios-device macos) → llama.xcframework
│
└─▶ Push to Target Repos
    ├─ foxterm/OpenSSL ← OpenSSL.xcframework
    ├─ foxterm/SSH ← libssh.xcframework
    ├─ foxterm/VNC ← libvncclient.xcframework
    ├─ foxterm/libssh2 ← libssh2.xcframework
    ├─ foxterm/curl ← curl.xcframework
    ├─ foxterm/libgit2 ← libgit2.xcframework
    ├─ foxterm/hermes ← hermes.xcframework
    └─ foxterm/Llama ← llama.xcframework
```

## Manual Build Trigger

### Build All

```bash
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=all
```

### Build Specific Libraries Only

```bash
# OpenSSL only
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=openssl

# OpenSSL + CSSH
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=openssl+cssh

# VNC only (OpenSSL is built automatically if the cache is missing)
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=vnc

# Curl only (OpenSSL and libssh2 are built automatically if their caches are missing)
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=curl

# OpenSSL + Curl
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=openssl+curl

# libssh2 only (OpenSSL is built automatically if the cache is missing)
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=libssh2

# libgit2 only (OpenSSL and libssh2 are built automatically if their caches are missing)
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=libgit2

# Hermes only
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=hermes

# Llama only (standalone, no OpenSSL needed)
gh workflow run build-xcframeworks.yml -R foxterm/xcframework_build -f build_libs=llama
```

## Local Build

### Prerequisites

```bash
# macOS
brew install cmake ninja libtool autoconf automake nasm pkg-config

# Xcode Command Line Tools
xcode-select --install
```

### Build OpenSSL

```bash
cd OpenSSL
bash build_xcframework.sh
```

### Build CSSH (libssh)

```bash
cd CSSH
# Ensure OpenSSL is built to ../openssl_xcframework_build/
bash build_xcframework.sh
```

### Build VNC (libvncserver)

```bash
cd VNC
# Ensure OpenSSL is built to ../openssl_xcframework_build/
bash build_xcframework.sh
```

### Build libssh2

```bash
cd LibSSH2
# Ensure OpenSSL is built to ../OpenSSL/openssl_xcframework_build/
bash build_xcframework.sh
```

### Build Curl (libcurl)

```bash
cd Curl
# Ensure OpenSSL and libssh2 are built
bash build_xcframework.sh
```

### Build libgit2

```bash
cd LibGit2
# Ensure OpenSSL and libssh2 are built
bash build_xcframework.sh
```

### Build Hermes

```bash
cd Hermes
bash build_xcframework.sh
```

### Build Llama (llama.cpp)

Uses the official llama.cpp build script (no custom build script in this repo):

```bash
# 1. Clone llama.cpp
git clone --depth 1 --branch v0.8.0 https://github.com/ggml-org/llama.cpp.git
cd llama.cpp

# 2. Build via official script (iOS Simulator, iOS Device, macOS)
./build-xcframework.sh ios-sim ios-device macos

# 3. Output: build-apple/llama.xcframework
```

## Repository Structure

```
xcframework_build/
├── .github/
│   └── workflows/
│       ├── build-xcframeworks.yml    # Build workflow
│       └── check-versions.yml        # Version check workflow
├── OpenSSL/
│   ├── build_xcframework.sh          # OpenSSL build script
│   └── openssl_xcframework_build/    # Build artifacts (gitignored)
├── CSSH/
│   ├── build_xcframework.sh          # libssh build script
│   └── xcframework_build/            # Build artifacts (gitignored)
├── VNC/
│   ├── build_xcframework.sh          # libvncserver build script
│   └── xcframework_build/            # Build artifacts (gitignored)
├── Curl/
│   ├── build_xcframework.sh          # curl build script
│   └── xcframework_build/            # Build artifacts (gitignored)
├── LibSSH2/
│   ├── build_xcframework.sh          # libssh2 build script
│   └── xcframework_build/            # Build artifacts (gitignored)
├── LibGit2/
│   ├── build_xcframework.sh          # libgit2 build script
│   └── xcframework_build/            # Build artifacts (gitignored)
├── Hermes/
│   ├── build_xcframework.sh          # Hermes build script
│   └── xcframework_build/            # Build artifacts (gitignored)
├── vnc_master_hash.txt               # libvncserver master branch tracking
├── llama_version.txt                 # llama.cpp version tracking (CI-maintained)
├── hermes_commit_hash.txt            # meta/hermes static_h commit tracking (CI-maintained)
├── README.md                         # English documentation
└── README_CN.md                      # Chinese documentation
```

## Environment Variables

Build scripts support overriding default configuration via environment variables:

| Variable | Description | Default Value |
|----------|-------------|---------------|
| `OPENSSL_VERSION` | OpenSSL version tag | `openssl-4.1.1` |
| `LIBSSH_VERSION` | libssh version number | `0.12.2` |
| `CURL_VERSION` | curl version number | `8.24.0` |
| `LIBSSH2_VERSION` | libssh2 version number | `1.11.1` |
| `LIBGIT2_VERSION` | libgit2 version number | `2.0.0` |
| `IOS_DEPLOYMENT_TARGET` | Hermes iOS deployment target | `17.0` |
| `MACOS_DEPLOYMENT_TARGET` | Hermes macOS deployment target | `14.0` |
| `BUILD_JOBS` | Hermes parallel build jobs | `sysctl hw.logicalcpu_max` |
| `OPENSSL_BUILD_DIR` | OpenSSL artifacts path (for CI) | Script relative path |
| `LIBSSH2_BUILD_DIR` | libssh2 artifacts path (for CI) | Script relative path |

> Note: Llama version is tracked via `llama_version.txt` (updated by CI from llama.cpp GitHub Latest Release). No local version variable.
> Hermes is pinned via `hermes_commit_hash.txt` (updated by CI from the `static_h` branch commit).

Example:
```bash
OPENSSL_VERSION="openssl-4.0.0" bash OpenSSL/build_xcframework.sh
```

## Secrets Configuration

| Secret | Description |
|--------|-------------|
| `GH_PAT` | GitHub Personal Access Token for cross-repository xcframework push |

PAT requires `repo` scope (classic), or for fine-grained tokens `Contents: Read and write`
on all of the repositories below. The token is also validated at the start of each run, so
an expired or revoked token fails fast with a clear error instead of after the build.
Tokens expire: if a push fails with `Invalid username or token`, regenerate the token and
update the `GH_PAT` secret. Used to push build artifacts to:
- `foxterm/OpenSSL`
- `foxterm/SSH`
- `foxterm/VNC`
- `foxterm/libssh2`
- `foxterm/curl`
- `foxterm/libgit2`
- `foxterm/hermes`
- `foxterm/Llama`

The workflow auto-creates `foxterm/libssh2`, `foxterm/libgit2` and `foxterm/hermes` when
they are missing and generates their `Package.swift`; the PAT therefore also needs
permission to create repositories (classic `repo` scope, or fine-grained
`Administration: Read and write`).

## Technical Details

### Build Targets

| Platform | Architecture | Minimum Version |
|----------|--------------|-----------------|
| macOS | arm64, x86_64 | macOS 14.0 |
| iOS | arm64 | iOS 17.0 |
| iOS Simulator | arm64 | iOS 17.0 |

### OpenSSL Trim List

<details>
<summary>Click to expand full trim list</summary>

**Disabled Protocols:**
- SSL 3.0, TLS 1.0, TLS 1.1, DTLS

**Disabled Encryption Algorithms:**
- ARIA, Camellia, CAST, IDEA, RC2, RC5, SEED, SM2, SM3, SM4, Whirlpool, BLAKE2, RMD160

**Disabled Features:**
- Compression, OCB, CT, PSK, SRP, SRTP, Scrypt, TS, CMS, GOST, KTLS, FIPS, SCTP

**Enabled for curl:**
- QUIC (HTTP/3) and ECH; `dgram` is kept enabled and SCTP is disabled explicitly

**Enabled for libgit2:**
- MD4 is kept enabled for NTLM authentication

**Disabled Modules:**
- Engine, Dynamic modules, Filenames tracking, Async operations

</details>

### libvncserver Dependencies

VNC build includes the following statically linked dependencies:
- libjpeg-turbo (no SIMD)
- libpng
- LZO 2.10

### curl Build Approach

`Curl/build_xcframework.sh` is adapted from [greatfire/curl-apple](https://github.com/greatfire/curl-apple/blob/main/build-apple.sh):

- Downloads the official `curl-<version>.tar.gz` release
- Builds optional dependencies statically per architecture: Brotli, zstd, nghttp2 (HTTP/2), nghttp3 + ngtcp2 (HTTP/3 over the OpenSSL QUIC API), libidn2 (IDN, with its bundled libunistring), libpsl (PSL)
- Configures a static libcurl per architecture with `--with-openssl`, reusing the per-target OpenSSL artifacts from `OpenSSL/openssl_xcframework_build`
- Enables HTTP/2, HTTP/3, WebSockets, ECH, HTTPS RR, proxy-HTTP3, SSL session export, HTTP Message Signatures (some are experimental), and the Apple GSS Framework (Kerberos/SPNEGO)
- Merges its optional static dependencies into `libcurl.a`; OpenSSL and libssh2 are separate xcframeworks, so SCP/SFTP support links against `libssh2.xcframework`
- Outputs `curl.xcframework` (library slices + `curl/` headers + `module.modulemap`); OpenSSL is **not** bundled
- Consumers link `curl`, `libssh2`, `OpenSSL`, `z`, `-liconv`, and `-framework GSS`; the macOS slice also requires `CoreFoundation` / `CoreServices` / `SystemConfiguration`
- LDAP/LDAPS, libgsasl and c-ares are not built (the built-in threaded resolver is used); libpsl uses its built-in PSL data without runtime IDNA conversion; Apple SecTrust/AppleIDN are not enabled (OpenSSL verification and libidn2 are used)

### libssh2 Build Approach

`LibSSH2/build_xcframework.sh`:

- Downloads the official libssh2 release tarball
- Builds static libssh2 per architecture against the per-target OpenSSL artifacts, with system zlib compression
- Outputs `libssh2.xcframework` (library slices + headers + `module.modulemap`); OpenSSL is **not** bundled
- Consumers link `libssh2`, `OpenSSL` and `z`
- CI auto-creates `foxterm/libssh2` and generates its `Package.swift`

### libgit2 Build Approach

`LibGit2/build_xcframework.sh`:

- Downloads the libgit2 release tarball (`v<version>`)
- Builds static libgit2 per architecture with OpenSSL (HTTPS, SHA-256, MD4 for NTLM), libssh2 (SSH), system zlib, iconv/i18n and the Apple GSS Framework (Negotiate)
- Outputs `libgit2.xcframework` (library slices + headers + `module.modulemap`); OpenSSL and libssh2 are **not** bundled
- Consumers link `libgit2`, `libssh2`, `OpenSSL`, `z`, `-liconv` and `-framework GSS`
- CI auto-creates `foxterm/libgit2` and generates its `Package.swift`

### Hermes Build Approach

`Hermes/build_xcframework.sh` builds static Hermes from a pinned `static_h` commit
(tracked in `hermes_commit_hash.txt`):

- Builds a host `hermesc` for bytecode generation
- Builds static Hermes for four architectures in Release mode with Node-API enabled
- Uses the FoxTerm/UChat release flags: debugger, memory instrumentation, Intl, test suite, fuzzers and dSYM disabled
- Enables ES6 block scoping and TDZ checks by default (`ES6BlockScoping` / `EnableTDZ`); upstream Hermes defaults both off
- Ships Hermes internal headers plus LLVH/LLVH-C and generated config headers, so `hermes/SynthTrace.h`, `llvh/Support/MemoryBuffer.h`, etc. can be included directly
- Merges `libhermesvm_a.a` + `libjsi.a` + `libboost_context.a` + `libhermesNapi.a` into `libhermes.a`
- Outputs `hermes.xcframework` (library slices + Hermes/JSI/Node-API headers + `module.modulemap`); module name is `hermes`
- Consumers link `hermes`, the C++ runtime (`-lc++`) and `-framework CoreFoundation` (Intl is disabled, so Foundation is not required)
- CI auto-creates `foxterm/hermes` and generates its `Package.swift`

### llama.cpp Build Approach

The Llama build **runs the official llama.cpp [build-xcframework.sh](https://github.com/ggml-org/llama.cpp/blob/master/build-xcframework.sh) directly** (no custom build script):

```bash
./build-xcframework.sh ios-sim ios-device macos
```

Official script handles everything:
- CMake + Xcode Generator, `Release` configuration
- Backends: `GGML_METAL=ON` (Apple GPU) + `GGML_BLAS=ON` (Accelerate) + CPU backend
- `GGML_METAL_EMBED_LIBRARY=ON`: embeds the `.metallib` into the library, no external resources needed
- Merges `libllama.a + libggml.a + libggml-base.a + libggml-cpu.a + libggml-metal.a + libggml-blas.a + libmtmd.a + libvendor-hash.a`
- Outputs a dynamic `llama.framework` per platform, then packages `build-apple/llama.xcframework`
- Version: latest GitHub Release tag (tracked in `llama_version.txt`, auto-detected by CI)

## License

Build scripts are licensed under the MIT License. Each dependency library follows its respective license:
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
