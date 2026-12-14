# Upload the four release-signing secrets to GitHub. Run once, by the owner:
#
#   powershell -ExecutionPolicy Bypass -File tool/set_release_secrets.ps1
#
# It reads the key from %USERPROFILE%\.sendme-release\ (outside the repository)
# and prints only the NAMES of the secrets it sets, never their values.
# Needs the GitHub CLI signed in with access to the repository (gh auth status).
param(
  [string]$Repo = 'JashPatel40/glm-measure',
  [string]$KeyFile = (Join-Path $env:USERPROFILE '.sendme-release\signing.env')
)

if (-not (Test-Path $KeyFile)) {
  Write-Error "Signing file not found: $KeyFile. See docs/RELEASE_PROCESS.md, 'Release key'."
  exit 1
}
$kv = @{}
foreach ($line in Get-Content $KeyFile) {
  if ($line -match '^\s*([A-Z_]+)=(.*)$') { $kv[$Matches[1]] = $Matches[2] }
}
foreach ($n in 'SENDME_KEYSTORE', 'SENDME_STORE_PASSWORD', 'SENDME_KEY_ALIAS', 'SENDME_KEY_PASSWORD') {
  if (-not $kv.ContainsKey($n) -or -not $kv[$n]) { Write-Error "$n is missing in $KeyFile"; exit 1 }
}
if (-not (Test-Path $kv['SENDME_KEYSTORE'])) { Write-Error 'The keystore file does not exist.'; exit 1 }

$secrets = [ordered]@{
  RELEASE_KEYSTORE_BASE64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($kv['SENDME_KEYSTORE']))
  RELEASE_STORE_PASSWORD  = $kv['SENDME_STORE_PASSWORD']
  RELEASE_KEY_ALIAS       = $kv['SENDME_KEY_ALIAS']
  RELEASE_KEY_PASSWORD    = $kv['SENDME_KEY_PASSWORD']
}
foreach ($name in $secrets.Keys) {
  gh secret set $name --body $secrets[$name] -R $Repo | Out-Null
  if ($LASTEXITCODE -ne 0) { Write-Error "Could not set $name"; exit 1 }
  Write-Host "set $name"
}
Write-Host 'Done. Check with: gh secret list -R' $Repo
