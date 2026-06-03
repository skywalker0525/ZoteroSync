param(
  [ValidateSet('A','B','Unknown')]
  [string]$ComputerRole = 'Unknown'
)

$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$verifyScript = Join-Path $scriptDir 'Verify_Zotero_OneDrive_Setup.ps1'
$runtimeSmokeScript = Join-Path $scriptDir 'Test_Zotero_Runtime_Smoke.ps1'
$settingsPath = Join-Path $scriptDir 'zotero-onedrive-settings.json'

foreach ($path in @($verifyScript, $runtimeSmokeScript, $settingsPath)) {
  if (-not (Test-Path -LiteralPath $path)) {
    throw "Missing required file: $path"
  }
}

function Invoke-CheckedScript {
  param(
    [Parameter(Mandatory=$true)][string]$Name,
    [Parameter(Mandatory=$true)][string]$Path
  )

  $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Path 2>&1
  $exitCode = $LASTEXITCODE
  [PSCustomObject]@{
    Name = $Name
    Path = $Path
    ExitCode = $exitCode
    Passed = ($exitCode -eq 0)
    Output = ($output -join "`n")
  }
}

$settings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
$pdfDir = Join-Path $scriptDir $settings.linkedPdfFolderName
$pdfCount = if (Test-Path -LiteralPath $pdfDir) {
  (Get-ChildItem -LiteralPath $pdfDir -Filter '*.pdf' -File -Force -ErrorAction SilentlyContinue | Measure-Object).Count
} else {
  0
}

$gitCommit = (& git rev-parse HEAD).Trim()
$gitRemote = (& git remote get-url origin).Trim()
$gitStatus = (@(& git status --short) -join "`n").Trim()

$checks = @()
$checks += Invoke-CheckedScript -Name 'Setup verifier' -Path $verifyScript
$checks += Invoke-CheckedScript -Name 'Runtime smoke test' -Path $runtimeSmokeScript

$reportDir = Join-Path $scriptDir 'AcceptanceReports'
New-Item -ItemType Directory -Path $reportDir -Force | Out-Null

$timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$safeComputer = ($env:COMPUTERNAME -replace '[^A-Za-z0-9_-]', '_')
$reportPath = Join-Path $reportDir "zotero-sync-acceptance-$safeComputer-$timestamp.json"

$report = [ordered]@{
  reportVersion = 1
  generatedAt = (Get-Date).ToString('o')
  computerName = $env:COMPUTERNAME
  computerRole = $ComputerRole
  gitCommit = $gitCommit
  gitRemote = $gitRemote
  gitStatus = $gitStatus
  zoteroSyncRoot = $scriptDir
  linkedPdfFolder = $pdfDir
  linkedPdfCount = $pdfCount
  checks = $checks
  nextEndToEndSteps = @(
    'On computer A, open Zotero and save one new paper with the Chrome Zotero Connector into any My Library collection.',
    'Wait for ZotMoov to move the PDF into ZoteroSync\ZoteroPapers, then let Zotero and OneDrive sync.',
    'On computer B, run this precheck, open Zotero, sync, and confirm the new item appears and the PDF opens.',
    'Repeat the same test from computer B to computer A.'
  )
}

$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $reportPath -Encoding UTF8

$failed = @($checks | Where-Object { -not $_.Passed })
if ($failed.Count -gt 0) {
  $failedNames = ($failed | ForEach-Object { $_.Name }) -join ', '
  Write-Host "Acceptance precheck report written to $reportPath"
  throw "Acceptance precheck failed: $failedNames"
}

[PSCustomObject]@{
  ComputerName = $env:COMPUTERNAME
  ComputerRole = $ComputerRole
  GitCommit = $gitCommit
  LinkedPdfFolder = $pdfDir
  LinkedPdfCount = $pdfCount
  ReportPath = $reportPath
  ChecksPassed = $checks.Count
} | Format-List

Write-Host 'ZoteroSync acceptance precheck passed.'
