# Point this clone at the shared hooks in .githooks. Run once after cloning:
#   powershell -ExecutionPolicy Bypass -File tool/install_hooks.ps1
# On macOS or Linux run: git config core.hooksPath .githooks
$ErrorActionPreference = 'Stop'
$root = git rev-parse --show-toplevel
if (-not (Test-Path (Join-Path $root '.githooks'))) {
  throw 'Run this from inside the repository: .githooks was not found.'
}
git -C $root config core.hooksPath .githooks
Write-Host 'Hooks installed: pre-commit (validators), commit-msg (Conventional Commits), pre-push (analyze, test, protected branches).'
Write-Host 'Check with: git config core.hooksPath'
