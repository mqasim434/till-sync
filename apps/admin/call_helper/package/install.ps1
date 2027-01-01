<#
  Installs "TillSync phone calls" for the signed-in Windows user.
  TillSync runs this from Settings; it can also be started by hand:

    powershell -ExecutionPolicy Bypass -File install.ps1

  Windows asks for administrator approval once, to trust this build's certificate.
  The package itself is installed without administrator rights, because it must
  belong to the user who runs TillSync.
#>
$ErrorActionPreference = 'Stop'
try {
  $cer = Join-Path $PSScriptRoot 'TillSyncCalls.cer'
  $msix = Join-Path $PSScriptRoot 'TillSyncCalls.msix'
  $thumbprint = [Security.Cryptography.X509Certificates.X509Certificate2]::new($cer).Thumbprint

  if (-not (Test-Path "Cert:\LocalMachine\TrustedPeople\$thumbprint")) {
    $import = Start-Process certutil.exe -Verb RunAs -WindowStyle Hidden -Wait -PassThru `
      -ArgumentList '-f', '-addstore', 'TrustedPeople', "`"$cer`""
    if ($import.ExitCode -ne 0) { throw "Windows did not accept the certificate (code $($import.ExitCode))." }
  }

  # Each build has its own signature, and Windows refuses a changed package with the same version.
  Get-AppxPackage -Name 'TillSync.CallHelper' | Remove-AppxPackage
  Add-AppxPackage -Path $msix
  Write-Output 'Phone calls are installed.'
}
catch {
  [Console]::Error.WriteLine($_.Exception.Message)
  exit 1
}
