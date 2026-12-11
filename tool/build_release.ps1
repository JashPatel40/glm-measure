# Build the release APK signed with the project's release key.
#
#   powershell -ExecutionPolicy Bypass -File tool/build_release.ps1
#
# The key and its passwords live OUTSIDE the repository, in
# %USERPROFILE%\.sendme-release\signing.env (see docs/RELEASE_PROCESS.md).
# They are loaded for this one build only and are never printed.
param([string]$KeyFile = (Join-Path $env:USERPROFILE '.sendme-release\signing.env'))

$names = @('SENDME_KEYSTORE', 'SENDME_STORE_PASSWORD', 'SENDME_KEY_ALIAS', 'SENDME_KEY_PASSWORD')
if (-not (Test-Path $KeyFile)) {
  Write-Error "Signing file not found: $KeyFile. See docs/RELEASE_PROCESS.md, 'Release key'."
  exit 1
}
foreach ($line in Get-Content $KeyFile) {
  if ($line -match '^\s*([A-Z_]+)=(.*)$' -and $names -contains $Matches[1]) {
    Set-Item "Env:$($Matches[1])" $Matches[2]
  }
}
foreach ($n in $names) {
  if (-not (Test-Path "Env:$n")) { Write-Error "$n is missing in $KeyFile"; exit 1 }
}

$code = 1
try {
  flutter build apk --release
  $code = $LASTEXITCODE
  if ($code -eq 0) {
    $apk = 'build\app\outputs\flutter-apk\app-release.apk'
    Write-Host ''
    Write-Host "APK:    $apk"
    Write-Host ('Size:   {0:N1} MB' -f ((Get-Item $apk).Length / 1MB))
    Write-Host ('SHA256: ' + (Get-FileHash $apk -Algorithm SHA256).Hash)
  }
} finally {
  foreach ($n in $names) { Remove-Item "Env:$n" -ErrorAction SilentlyContinue }
}
exit $code
