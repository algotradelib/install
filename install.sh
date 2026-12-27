#!/bin/sh
# Installs cmdatl, atlc, algotradelib and atlbroker on Linux and macOS:
#
#   curl -fsSL https://raw.githubusercontent.com/algotradelib/install/main/install.sh | sh
#   curl -fsSL https://raw.githubusercontent.com/algotradelib/install/main/install.sh | sh -s -- --prefix ~/.local atlc
#
# Each tool comes from its latest GitHub release, or from the package of its main branch when it has none.

# The braces make the shell read the whole script before it runs any of it.
{
  # zsh splits words as sh does only when told to.
  if [ -n "${ZSH_VERSION:-}" ]; then emulate sh; fi
  set -eu
  umask 022

  github=https://github.com/algotradelib
  registry=https://ghcr.io

  usage() {
    cat << 'END'
Usage: install.sh [--prefix DIR] [--from-source] [TOOL...]

  TOOL           cmdatl (with atlc and algotradelib, which it needs), atlc, algotradelib or atlbroker; cmdatl by default
  --prefix DIR   the folder to install in; /usr/local by default
  --from-source  build the tools here instead of downloading them
END
  }

  fail() {
    printf 'install.sh: %s\nNothing was installed.\n' "$*" >&2
    exit 1
  }

  # The tag of a tool's latest release, or nothing when it has none.
  latest_tag() {
    page=$(curl -fsSLI -o /dev/null -w '%{url_effective}' "$github/$1/releases/latest") || fail "cannot reach $github/$1"
    case $page in */releases/tag/*) echo "${page##*/}" ;; esac
  }

  sha256() {
    if command -v sha256sum > /dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d ' ' -f 1
  }

  # download TOOL TAG: its archive from that release, or from the main package without a tag, unpacked in $out.
  download() {
    file=$1-$platform.tar.gz
    channel=main-$platform
    if [ "$1" = algotradelib ]; then
      file=algotradelib.tar.gz
      channel=main
    fi
    echo "Downloading $1 ${2:-(development version)}"
    if [ -n "$2" ]; then
      url=$github/$1/releases/download/$2/$file
      sum=$(curl -fsSL "$url.sha256" | cut -d ' ' -f 1)
      curl -fsSL -o "$work/$file" "$url" || fail "cannot download $url"
    else
      url=$registry/v2/algotradelib/$1
      token=$(curl -fsSL "$registry/token?scope=repository:algotradelib/$1:pull" | sed 's/.*"token":"\([^"]*\)".*/\1/')
      sum=$(curl -fsSL -H "Authorization: Bearer $token" -H 'Accept: application/vnd.oci.image.manifest.v1+json' \
        "$url/manifests/$channel" | sed -n 's/.*"layers":\[{[^}]*"digest":"sha256:\([0-9a-f]*\)".*/\1/p')
      curl -fsSL -H "Authorization: Bearer $token" -o "$work/$file" "$url/blobs/sha256:$sum" ||
        fail "cannot download the package of $1"
    fi
    { [ -n "$sum" ] && [ "$(sha256 "$work/$file")" = "$sum" ]; } || fail "the checksum of $file is wrong or missing"
    tar -xzf "$work/$file" -C "$out"
  }

  # build TOOL TAG: that tag, or main without one, built and installed in $out.
  build() {
    echo "Building $1 ${2:-(development version)}"
    src=$work/src/$1
    to=$out/$1
    auth_env=OFF
    if [ "$(uname -s)" = Linux ]; then auth_env=ON; fi
    {
      git clone -q --depth 1 ${2:+--branch "$2"} "$github/$1.git" "$src" &&
        case $1 in
          algotradelib)
            cmake -S "$src" -B "$src/build" -DCMAKE_INSTALL_PREFIX="$to" -DCMAKE_INSTALL_LIBDIR=lib &&
              cmake --build "$src/build" --target install
            ;;
          cmdatl)
            cmake -S "$src" -B "$src/build" -DCMAKE_BUILD_TYPE=Release -DCMDATL_FETCH_DEPS=ON \
              -DCMDATL_AUTH_ENV=$auth_env -Dalgotradelib_DIR="$out/algotradelib/lib/cmake/algotradelib" &&
              cmake --build "$src/build" && cmake --install "$src/build" --prefix "$to"
            ;;
          atlc) cargo install --locked --no-track --path "$src" --root "$to" ;;
          atlbroker)
            cargo install --locked --no-track --path "$src" --root "$to" && mkdir -p "$to/share/atlbroker" &&
              cp -R "$src/skills" "$to/share/atlbroker/"
            ;;
        esac && cp "$src/LICENSE" "$to/"
    } > "$work/log" 2>&1 || {
      tail -n 30 "$work/log" >&2
      fail "building $1 failed. It needs Git, and Rust 1.89 or later for atlc and atlbroker, and: $needs"
    }
  }

  # Runs a program once, before anything is installed.
  start() {
    "$out/$1/bin/$1" --version > "$work/log" 2>&1 || {
      cat "$work/log" >&2
      fail "$1 does not start on this system. Install what it needs, or use --from-source: $needs"
    }
  }

  # Copies a tool into the prefix in place of its older files; the copies get new dates, so cmdatl builds cached
  # strategies again.
  copy() {
    mkdir -p "$out/$1/share/doc/$1"
    for file in LICENSE THIRD-PARTY-LICENSES README.md; do
      if [ -f "$out/$1/$file" ]; then mv "$out/$1/$file" "$out/$1/share/doc/$1/"; fi
    done
    $sudo rm -rf "$prefix/bin/$1" "$prefix/include/$1" "$prefix/lib/cmake/$1" "$prefix/share/$1" "$prefix/share/doc/$1"
    $sudo cp -R "$out/$1/." "$prefix/"
  }

  prefix=
  source=
  tools=
  while [ $# -gt 0 ]; do
    case $1 in
      --prefix)
        [ -n "${2:-}" ] || fail "--prefix needs a folder"
        prefix=$2
        shift
        ;;
      --from-source) source=yes ;;
      -h | --help)
        usage
        exit 0
        ;;
      cmdatl) tools="$tools cmdatl atlc algotradelib" ;;
      atlc | algotradelib | atlbroker) tools="$tools $1" ;;
      *)
        usage >&2
        fail "unknown argument $1"
        ;;
    esac
    shift
  done
  tools="${tools:- cmdatl atlc algotradelib} "

  # Windows' tools have their own script, beside this one in a checkout.
  case $(uname -s) in
    MINGW* | MSYS*)
      work=$(mktemp -d)
      trap 'rm -rf "$work"' EXIT
      script=$(dirname "$0")/install.ps1
      if ! [ -f "$0" ] || ! [ -f "$script" ]; then
        script=$work/install.ps1
        curl -fsSL -o "$script" https://raw.githubusercontent.com/algotradelib/install/main/install.ps1 ||
          fail "cannot download install.ps1"
      fi
      for tool in $tools; do set -- "$@" "$tool"; done
      if [ -n "$source" ]; then set -- "$@" -FromSource; fi
      if [ -n "$prefix" ]; then set -- "$@" -Prefix "$(cygpath -aw "$prefix")"; fi
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -aw "$script")" "$@"
      exit
      ;;
  esac

  prefix=${prefix:-/usr/local}
  case $prefix in /*) ;; *) prefix=$PWD/$prefix ;; esac
  for dir in bin include lib lib/cmake share share/doc; do
    [ ! -L "$prefix/$dir" ] || fail "$prefix/$dir is a link; use --prefix for another folder"
  done

  if [ "$(uname -s)" = Darwin ]; then
    needs="brew install cmake boost openssl"
  elif command -v apt-get > /dev/null; then
    needs="sudo apt-get install g++ cmake libboost-json-dev libssl-dev"
  else
    needs="CMake, a C++17 compiler, OpenSSL 3 and Boost 1.87 or later with Boost.JSON"
  fi
  case "$(uname -s)-$(uname -m)" in
    Linux-x86_64) platform=linux-x64 ;;
    Linux-aarch64 | Linux-arm64) platform=linux-arm64 ;;
    Darwin-arm64) platform=macos-arm64 ;;
    *) [ -n "$source" ] || fail "there is no package for $(uname -s) on $(uname -m); try --from-source" ;;
  esac

  # In the home folder, not /tmp: a cmdatl built here keeps the path of the library it was built with, and looks there
  # first, so nobody else may be able to make that folder again.
  work=$(mktemp -d "$HOME/.algotradelib-install.XXXXXX")
  trap 'rm -rf "$work"' EXIT
  trap 'exit 1' HUP INT PIPE TERM
  out=$work/out
  mkdir "$out"

  # The library's version, which cmdatl decides: downloaded after it, but built before it.
  library=
  if [ -n "$source" ]; then order="algotradelib cmdatl atlc atlbroker"; else order="cmdatl algotradelib atlc atlbroker"; fi
  for tool in $order; do
    case $tools in *" $tool "*) ;; *) continue ;; esac
    if [ "$tool" = algotradelib ] && [ -n "$library" ]; then
      case $library in *.*.*.*) tag= ;; *) tag=v$library ;; esac
    else
      tag=$(latest_tag "$tool")
    fi
    if [ -n "$source" ]; then build "$tool" "$tag"; else download "$tool" "$tag"; fi
    if [ "$tool" != algotradelib ]; then start "$tool"; fi
    if [ "$tool" = cmdatl ]; then library=$("$out/cmdatl/bin/cmdatl" env --value algotradelib); fi
  done
  if [ -n "$library" ]; then
    version=$(sed -n 's/^set(PACKAGE_VERSION "\(.*\)")$/\1/p' \
      "$out/algotradelib/lib/cmake/algotradelib/algotradelibConfigVersion.cmake")
    [ "$version" = "$library" ] || fail "cmdatl needs algotradelib $library, not $version"
  fi

  sudo=
  if ! mkdir -p "$prefix/bin" 2> /dev/null || ! [ -w "$prefix" ] || ! [ -w "$prefix/bin" ]; then
    sudo=sudo
    echo "Copying to $prefix with sudo"
    sudo mkdir -p "$prefix" || fail "cannot write to $prefix; use --prefix for another folder"
  fi
  for tool in $order; do
    case $tools in *" $tool "*) copy "$tool" ;; esac
  done
  echo "Installed in $prefix:$tools"

  case $tools in
    *" algotradelib "*)
      mkdir "$work/probe"
      printf 'cmake_minimum_required(VERSION 3.20)\nproject(probe CXX)\nfind_package(algotradelib CONFIG REQUIRED)\n' \
        > "$work/probe/CMakeLists.txt"
      if ! cmake -S "$work/probe" -B "$work/probe/build" -Dalgotradelib_DIR="$prefix/lib/cmake/algotradelib" \
        > "$work/log" 2>&1; then
        echo "To compile strategies, algotradelib also needs: $needs"
        echo "Boost has to be 1.87 or later; where the system's is older: https://github.com/algotradelib/algotradelib"
      fi
      ;;
  esac
  for tool in cmdatl atlc atlbroker; do
    case $tools in *" $tool "*) ;; *) continue ;; esac
    if [ "$(command -v "$tool" || true)" != "$prefix/bin/$tool" ]; then
      echo "Put $prefix/bin first on your PATH: export PATH=\"$prefix/bin:\$PATH\""
      break
    fi
  done
}
