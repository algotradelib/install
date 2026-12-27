# algotradelib/install

<!-- badges: start -->
[![install-check](https://github.com/algotradelib/install/actions/workflows/install-check.yaml/badge.svg?branch=main)](https://github.com/algotradelib/install/actions/workflows/install-check.yaml?query=branch%3Amain)
<!-- badges: end -->

Installs [cmdatl](https://github.com/algotradelib/cmdatl), [atlc](https://github.com/algotradelib/atlc), [algotradelib](https://github.com/algotradelib/algotradelib) and [atlbroker](https://github.com/algotradelib/atlbroker) on Linux, macOS and Windows.

On Linux and macOS:

```sh
curl -fsSL https://raw.githubusercontent.com/algotradelib/install/main/install.sh | sh
```

On Windows, in PowerShell:

```powershell
irm https://raw.githubusercontent.com/algotradelib/install/main/install.ps1 | iex
```

This installs cmdatl, with the atlc and algotradelib it needs, in `/usr/local`, or in `%LOCALAPPDATA%\Programs\atls` on Windows, where it also adds the `bin` folder to your `PATH`.
Name the tools to install others, and a folder to install elsewhere:

```sh
curl -fsSL https://raw.githubusercontent.com/algotradelib/install/main/install.sh | sh -s -- --prefix ~/.local atlc atlbroker
```

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/algotradelib/install/main/install.ps1))) -Prefix C:\atls atlc atlbroker
```

- Packages exist for Linux on x64 and arm64, macOS on Apple silicon, and Windows on x64; cmdatl's needs Ubuntu 26.04, or another glibc-based Linux as new.
- `--from-source` (`-FromSource`) builds the tools instead; it needs Git, and Rust 1.89 or later for atlc and atlbroker.
- cmdatl and algotradelib need CMake, a C++17 compiler, OpenSSL 3 or later and Boost 1.87 or later: `brew install cmake boost openssl`, or `sudo apt-get install g++ cmake libboost-json-dev libssl-dev`.
  Where the system's Boost is older, as on Ubuntu 24.04, [algotradelib's documentation](https://github.com/algotradelib/algotradelib/blob/main/doxygen/index.md) says how to get a newer one.
- Run the same command again to update.

To remove a tool, delete its program in `bin/` and its folders in `include/`, `lib/cmake/`, `share/` and `share/doc/`.
