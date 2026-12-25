# Install pterocli from the public distribution repository on Windows.
#
# Environment variables:
#   PTEROCLI_VERSION      Release version without the leading "v" (default: latest)
#   PTEROCLI_INSTALL_DIR  Installation directory (default: %LOCALAPPDATA%\Programs\pterocli)
#   PTEROCLI_REPOSITORY   owner/repository (default: devceanias/ptero-cli-distro)
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$repository = if ($env:PTEROCLI_REPOSITORY) { $env:PTEROCLI_REPOSITORY } else { 'devceanias/ptero-cli-distro' }
$installDir = if ($env:PTEROCLI_INSTALL_DIR) { $env:PTEROCLI_INSTALL_DIR } else { Join-Path $env:LOCALAPPDATA 'Programs\pterocli' }

try {
    $osArch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
} catch {
    $osArch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'Arm64' } else { 'X64' }
}
switch ($osArch) {
    'X64' { $arch = 'amd64' }
    'Arm64' { $arch = 'arm64' }
    default { throw "Unsupported architecture: $osArch" }
}

if ($env:PTEROCLI_VERSION) {
    $version = $env:PTEROCLI_VERSION.TrimStart('v')
} else {
    $latest = Invoke-RestMethod -Uri "https://api.github.com/repos/$repository/releases/latest" -Headers @{ 'User-Agent' = 'pterocli-installer' }
    if (-not $latest.tag_name) { throw 'Could not determine the latest release version.' }
    $version = $latest.tag_name.TrimStart('v')
}

$asset = "pterocli_${version}_windows_${arch}.zip"
$baseUrl = "https://github.com/$repository/releases/download/v$version"

$temp = Join-Path ([System.IO.Path]::GetTempPath()) ("pterocli-install-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $temp -Force | Out-Null
try {
    Write-Host "Downloading pterocli $version (windows/$arch)..."
    $archive = Join-Path $temp $asset
    $sums = Join-Path $temp 'SHA256SUMS'
    Invoke-WebRequest -Uri "$baseUrl/$asset" -OutFile $archive -UseBasicParsing
    Invoke-WebRequest -Uri "$baseUrl/SHA256SUMS" -OutFile $sums -UseBasicParsing

    $expected = $null
    foreach ($line in Get-Content $sums) {
        $parts = $line -split '\s+', 2
        if ($parts.Count -eq 2 -and ($parts[1].Trim() -eq $asset -or $parts[1].Trim() -eq "*$asset")) {
            $expected = $parts[0].Trim()
            break
        }
    }
    if (-not $expected) { throw "$asset is not listed in SHA256SUMS." }

    $actual = (Get-FileHash -Path $archive -Algorithm SHA256).Hash
    if ($actual.ToLowerInvariant() -ne $expected.ToLowerInvariant()) {
        throw "Checksum mismatch for $asset."
    }

    $extract = Join-Path $temp 'extract'
    Expand-Archive -Path $archive -DestinationPath $extract -Force
    $binary = Join-Path $extract 'pterocli.exe'
    if (-not (Test-Path -LiteralPath $binary -PathType Leaf)) {
        throw 'The archive does not contain pterocli.exe.'
    }

    New-Item -ItemType Directory -Path $installDir -Force | Out-Null
    $target = Join-Path $installDir 'pterocli.exe'
    Copy-Item -Path $binary -Destination $target -Force

    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $entries = @()
    if ($userPath) { $entries = $userPath -split ';' | Where-Object { $_ -ne '' } }
    if ($entries -notcontains $installDir) {
        $newPath = (@($entries) + $installDir) -join ';'
        [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')
    }
    if (($env:Path -split ';') -notcontains $installDir) {
        $env:Path = "$env:Path;$installDir"
    }

    Write-Host "Installed $target"
} finally {
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
}
