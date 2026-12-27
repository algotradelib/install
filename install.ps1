# Installs cmdatl, atlc, algotradelib and atlbroker on Windows:
#
#   irm https://raw.githubusercontent.com/algotradelib/install/main/install.ps1 | iex
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/algotradelib/install/main/install.ps1))) atlc atlbroker
#
# Each tool comes from its latest GitHub release, or from the package of its main branch when it has none.
[CmdletBinding(PositionalBinding = $false)]
param(
  [Parameter(ValueFromRemainingArguments = $true)][string[]]$Tool,
  [string]$Prefix,
  [switch]$FromSource,
  [switch]$Help
)

# A scope of its own: with iex, the lines below run in the user's session.
& {
  $ErrorActionPreference = 'Stop'
  $ProgressPreference = 'SilentlyContinue' # Windows PowerShell downloads slowly while it draws the bar

  $github = 'https://github.com/algotradelib'
  $registry = 'https://ghcr.io'
  $needs = "CMake, Visual Studio's C++ compiler, Boost 1.87 or later and OpenSSL 3.2 or later. For the last two: " +
    'vcpkg install --triplet x64-windows-static-md-release boost-asio boost-beast boost-crc boost-json openssl'
  $usage = @'
Usage: install.ps1 [-Prefix DIR] [-FromSource] [TOOL...]

  TOOL         cmdatl (with atlc and algotradelib, which it needs), atlc, algotradelib or atlbroker; cmdatl by default
  -Prefix DIR  the folder to install in; %LOCALAPPDATA%\Programs\atls by default
  -FromSource  build the tools here instead of downloading them
'@

  function Fail($why) {
    throw "install.ps1: $why`nNothing was installed."
  }

  # Runs a program with its output in the log; whether it succeeded.
  function Invoke-Logged($program, $arguments) {
    $ErrorActionPreference = 'Continue' # Windows PowerShell stops at a program's first line on stderr otherwise
    & $program @arguments *>> "$work\log"
    $LASTEXITCODE -eq 0
  }

  # The tag of a tool's latest release, or nothing when it has none.
  function Get-LatestTag($name) {
    $request = [Net.WebRequest]::Create("$github/$name/releases/latest")
    $request.Method = 'HEAD'
    $response = $request.GetResponse()
    $page = $response.ResponseUri.AbsoluteUri
    $response.Close()
    if ($page -like '*/releases/tag/*') { ($page -split '/')[-1] }
  }

  # A tool's archive from that release, or from the main package without a tag, unpacked in $out.
  function Get-Archive($name, $tag) {
    $file = "$name-windows-x64.tar.gz"
    $channel = 'main-windows-x64'
    if ($name -eq 'algotradelib') {
      $file = 'algotradelib.tar.gz'
      $channel = 'main'
    }
    $from = if ($tag) { $tag } else { '(development version)' }
    Write-Host "Downloading $name $from"
    try {
      if ($tag) {
        $url = "$github/$name/releases/download/$tag/$file"
        Invoke-WebRequest -UseBasicParsing "$url.sha256" -OutFile "$work\$file.sha256"
        $sum = ((Get-Content -Raw "$work\$file.sha256") -split '\s')[0]
        Invoke-WebRequest -UseBasicParsing $url -OutFile "$work\$file"
      } else {
        $url = "$registry/v2/algotradelib/$name"
        $token = (Invoke-RestMethod "$registry/token?scope=repository:algotradelib/${name}:pull").token
        $login = @{ Authorization = "Bearer $token" }
        $accept = @{ Authorization = "Bearer $token"; Accept = 'application/vnd.oci.image.manifest.v1+json' }
        Invoke-WebRequest -UseBasicParsing "$url/manifests/$channel" -Headers $accept -OutFile "$work\manifest"
        $digest = (Get-Content -Raw "$work\manifest" | ConvertFrom-Json).layers[0].digest
        $sum = $digest -replace '^sha256:', ''
        Invoke-WebRequest -UseBasicParsing "$url/blobs/$digest" -Headers $login -OutFile "$work\$file"
      }
    } catch {
      Fail "cannot download the package of ${name}: $($_.Exception.Message)"
    }
    if ((Get-FileHash "$work\$file" -Algorithm SHA256).Hash -ne $sum) { Fail "the checksum of $file is wrong" }
    # Windows' own tar: one of Git's on PATH takes C: for a host.
    if (-not (Invoke-Logged "$env:SystemRoot\System32\tar.exe" @('-xzf', "$work\$file", '-C', $out))) {
      Fail "$file cannot be unpacked"
    }
  }

  # That tag, or main without one, built and installed in $out.
  function Build-Tool($name, $tag) {
    $from = if ($tag) { $tag } else { '(development version)' }
    Write-Host "Building $name $from"
    $src = "$work\src\$name"
    $to = "$out\$name"
    $clone = @('clone', '-q', '--depth', '1') + $(if ($tag) { '--branch', $tag }) + "$github/$name.git", $src
    $configure = @('-S', $src, '-B', "$src\build")
    if ($name -eq 'cmdatl') {
      $configure += '-DCMDATL_FETCH_DEPS=ON', '-DCMDATL_AUTH_ENV=ON',
      "-Dalgotradelib_DIR:PATH=$out\algotradelib\lib\cmake\algotradelib"
    } else {
      $configure += '-DCMAKE_INSTALL_LIBDIR=lib'
    }
    $built = (Invoke-Logged 'git' $clone) -and $(
      if ($name -in 'cmdatl', 'algotradelib') {
        (Invoke-Logged 'cmake' $configure) -and
        (Invoke-Logged 'cmake' @('--build', "$src\build", '--config', 'Release')) -and
        (Invoke-Logged 'cmake' @('--install', "$src\build", '--config', 'Release', '--prefix', $to))
      } else {
        Invoke-Logged 'cargo' @('install', '--locked', '--no-track', '--path', $src, '--root', $to)
      }
    )
    if (-not $built) {
      Get-Content "$work\log" -Tail 30 | Write-Host
      Fail "building $name failed. It needs Git, and Rust 1.89 or later for atlc and atlbroker, and: $needs"
    }
    if ($name -eq 'atlbroker') {
      New-Item -ItemType Directory "$to\share\atlbroker" | Out-Null
      Copy-Item -Recurse "$src\skills" "$to\share\atlbroker"
    }
    Copy-Item "$src\LICENSE" $to
  }

  # Copies a tool into the prefix in place of its older files; the copies get new dates, so cmdatl builds cached
  # strategies again.
  function Copy-Tool($name) {
    $doc = "$out\$name\share\doc\$name"
    New-Item -ItemType Directory -Force $doc | Out-Null
    foreach ($file in 'LICENSE', 'THIRD-PARTY-LICENSES', 'README.md') {
      if (Test-Path "$out\$name\$file") { Move-Item -Force "$out\$name\$file" $doc }
    }
    $now = Get-Date
    Get-ChildItem -Recurse -File "$out\$name" | ForEach-Object { $_.LastWriteTime = $now }
    foreach ($old in "bin\$name.exe", "include\$name", "lib\cmake\$name", "share\$name", "share\doc\$name") {
      if (Test-Path -LiteralPath "$Prefix\$old") { Remove-Item -Recurse -Force -LiteralPath "$Prefix\$old" }
    }
    Copy-Item -Recurse -Force "$out\$name\*" $Prefix
  }

  if ($Help) { return $usage }
  $tools = @(
    foreach ($name in $(if ($Tool) { $Tool } else { 'cmdatl' })) {
      switch ($name) {
        'cmdatl' { 'cmdatl', 'atlc', 'algotradelib' }
        { $_ -in 'atlc', 'algotradelib', 'atlbroker' } { $_ }
        default {
          Write-Host $usage
          Fail "unknown argument $name"
        }
      }
    }
  )
  if (-not $Prefix) { $Prefix = "$env:LOCALAPPDATA\Programs\atls" }
  $Prefix = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Prefix)
  foreach ($dir in 'bin', 'include', 'lib', 'lib\cmake', 'share', 'share\doc') {
    $link = (Get-Item -Force -LiteralPath "$Prefix\$dir" -ErrorAction Ignore).LinkType
    if ($link) { Fail "$Prefix\$dir is a link; use -Prefix for another folder" }
  }

  # In the user's own folder: a cmdatl built here keeps the path of the library it was built with, and looks there first,
  # so nobody else may be able to make that folder again.
  $work = "$env:LOCALAPPDATA\algotradelib-install." + [guid]::NewGuid()
  $out = "$work\out"
  New-Item -ItemType Directory $out | Out-Null
  try {
    # The library's version, which cmdatl decides: downloaded after it, but built before it.
    $library = ''
    $order = if ($FromSource) { 'algotradelib', 'cmdatl' } else { 'cmdatl', 'algotradelib' }
    $order = @($order + 'atlc', 'atlbroker' | Where-Object { $_ -in $tools })
    foreach ($name in $order) {
      if ($name -eq 'algotradelib' -and $library) {
        $tag = if ($library -notlike '*.*.*.*') { "v$library" }
      } else {
        $tag = Get-LatestTag $name
      }
      if ($FromSource) { Build-Tool $name $tag } else { Get-Archive $name $tag }
      if ($name -ne 'algotradelib' -and -not (Invoke-Logged "$out\$name\bin\$name.exe" @('--version'))) {
        Get-Content "$work\log" -Tail 30 | Write-Host
        Fail "$name does not start. It needs Microsoft's Visual C++ runtime: https://aka.ms/vs/17/release/vc_redist.x64.exe"
      }
      if ($name -eq 'cmdatl') { $library = & "$out\cmdatl\bin\cmdatl.exe" env --value algotradelib }
    }
    if ($library) {
      $config = Get-Content -Raw "$out\algotradelib\lib\cmake\algotradelib\algotradelibConfigVersion.cmake"
      $version = [regex]::Match($config, 'set\(PACKAGE_VERSION "(.*?)"\)').Groups[1].Value
      if ($version -ne $library) { Fail "cmdatl needs algotradelib $library, not $version" }
    }

    New-Item -ItemType Directory -Force $Prefix | Out-Null
    foreach ($name in $order) { Copy-Tool $name }
    Write-Host "Installed in ${Prefix}: $order"

    if ('algotradelib' -in $order) {
      New-Item -ItemType Directory "$work\probe" | Out-Null
      Set-Content "$work\probe\CMakeLists.txt" ("cmake_minimum_required(VERSION 3.20)`nproject(probe CXX)`n" +
        'find_package(algotradelib CONFIG REQUIRED)')
      $probe = '-S', "$work\probe", '-B', "$work\probe\build", "-Dalgotradelib_DIR:PATH=$Prefix\lib\cmake\algotradelib"
      if (-not (Get-Command cmake -ErrorAction Ignore) -or -not (Invoke-Logged 'cmake' $probe)) {
        Write-Host "To compile strategies, algotradelib also needs: $needs"
        Write-Host "Set CMAKE_PREFIX_PATH to vcpkg's folder of them, as C:/vcpkg/installed/x64-windows-static-md-release"
      }
    }
  } finally {
    Remove-Item -Recurse -Force $work
  }

  $bin = "$Prefix\bin"
  if (($env:Path -split ';') -notcontains $bin) { $env:Path = "$bin;$env:Path" }
  $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
  $path = $key.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
  if (($path -split ';') -notcontains $bin) {
    $key.SetValue('Path', "$bin;$path", 'ExpandString')
    # Setting any variable this way tells the open programs that the variables changed.
    [Environment]::SetEnvironmentVariable('ATLS_INSTALL', '1', 'User')
    [Environment]::SetEnvironmentVariable('ATLS_INSTALL', [NullString]::Value, 'User')
    Write-Host "Added $bin to your PATH: open a new terminal to use it elsewhere"
  }
  $key.Close()
}
