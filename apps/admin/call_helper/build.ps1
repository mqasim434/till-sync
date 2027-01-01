<#
  Builds the signed "TillSync phone calls" package (Windows only).
  Needs the .NET 10 SDK and the Windows SDK (installed with Visual Studio's C++ tools).

    powershell -ExecutionPolicy Bypass -File build.ps1 -Out <folder> [-Version 1.2.3]

  Every build signs with a fresh self-signed certificate and then deletes its key,
  so the certificate a till trusts can never sign anything else.
#>
param(
  [Parameter(Mandatory)] [string] $Out,
  [string] $Version = '1.0.0'
)
$ErrorActionPreference = 'Stop'
$publisher = 'CN=TillSync Call Helper'

function Invoke-Tool([string] $Path, [string[]] $Arguments) {
  & $Path @Arguments | Out-Host
  if ($LASTEXITCODE -ne 0) { throw "$Path failed with exit code $LASTEXITCODE" }
}

function Find-SdkTool([string] $Name) {
  $root = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
  $tool = Get-ChildItem "$root\10.*\x64\$Name" -ErrorAction SilentlyContinue |
    Sort-Object { [version] $_.Directory.Parent.Name } | Select-Object -Last 1
  if (-not $tool) { throw "$Name not found. Install the Windows 11 SDK." }
  $tool.FullName
}

if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
  throw 'The .NET 10 SDK is needed to build the phone call helper: https://dotnet.microsoft.com/download'
}
$makeappx = Find-SdkTool 'makeappx.exe'
$signtool = Find-SdkTool 'signtool.exe'

# Package versions are always four numbers; drop suffixes such as "-beta".
$numbers = @(($Version -replace '[^0-9.].*$', '').Split('.') | Where-Object { $_ }) + @('0', '0', '0')
$packageVersion = '{0}.{1}.{2}.0' -f $numbers[0..2]

$work = Join-Path ([IO.Path]::GetTempPath()) ('tillsync-calls-' + [guid]::NewGuid())
$layout = Join-Path $work 'layout'
New-Item -ItemType Directory -Force $layout, $Out | Out-Null
$cert = $null
try {
  Invoke-Tool 'dotnet' @('publish', "$PSScriptRoot\TillSyncCalls.csproj", '-c', 'Release', '-o', $layout, '--nologo')
  (Get-Content "$PSScriptRoot\package\AppxManifest.xml" -Raw).Replace('__VERSION__', $packageVersion) |
    Set-Content "$layout\AppxManifest.xml" -Encoding UTF8
  Copy-Item "$PSScriptRoot\..\assets\app_icon.png" "$layout\logo.png"

  $msix = Join-Path $Out 'TillSyncCalls.msix'
  Invoke-Tool $makeappx @('pack', '/o', '/d', $layout, '/p', $msix)

  $cert = New-SelfSignedCertificate -Type Custom -Subject $publisher -KeyUsage DigitalSignature `
    -CertStoreLocation 'Cert:\CurrentUser\My' -NotAfter (Get-Date).AddYears(10) `
    -TextExtension @('2.5.29.37={text}1.3.6.1.5.5.7.3.3', '2.5.29.19={text}')
  Invoke-Tool $signtool @('sign', '/fd', 'SHA256', '/sha1', $cert.Thumbprint, $msix)
  Export-Certificate -Cert $cert -FilePath (Join-Path $Out 'TillSyncCalls.cer') | Out-Null
  Copy-Item "$PSScriptRoot\package\install.ps1" $Out
}
finally {
  if ($cert) { Remove-Item "Cert:\CurrentUser\My\$($cert.Thumbprint)" -DeleteKey }
  Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "Built $msix ($packageVersion)"
