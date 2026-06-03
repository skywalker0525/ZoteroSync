param(
  [string]$OneDriveRoot = '',
  [ValidateSet('A','B','Unknown')]
  [string]$ComputerRole = 'B',
  [string]$RepositoryUrl = 'https://github.com/skywalker0525/ZoteroSync.git',
  [switch]$SkipRuntimeChecks
)

$ErrorActionPreference = 'Stop'

function Find-DefaultOneDriveRoot {
  $candidates = @(
    $env:OneDriveCommercial,
    $env:OneDriveConsumer,
    $env:OneDrive
  ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }

  if ($candidates.Count -gt 0) {
    return $candidates[0]
  }

  $userProfileMatches = Get-ChildItem -LiteralPath $env:USERPROFILE -Directory -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -like 'OneDrive*' } |
    Select-Object -ExpandProperty FullName

  if ($userProfileMatches.Count -gt 0) {
    return $userProfileMatches[0]
  }

  throw 'Could not locate a local OneDrive root. Pass -OneDriveRoot "C:\path\to\OneDrive".'
}

function Invoke-RepoCommand {
  param(
    [Parameter(Mandatory=$true)][string]$Command,
    [Parameter(Mandatory=$false)][string]$WorkingDirectory = ''
  )

  $oldLocation = Get-Location
  try {
    if ($WorkingDirectory) {
      Set-Location -LiteralPath $WorkingDirectory
    }
    Invoke-Expression $Command
    if ($LASTEXITCODE -ne 0) {
      throw "Command failed with exit code $LASTEXITCODE`: $Command"
    }
  }
  finally {
    Set-Location $oldLocation
  }
}

function Find-ZoteroExecutable {
  $candidates = @(
    'C:\Program Files\Zotero\zotero.exe',
    (Join-Path $env:LOCALAPPDATA 'Programs\Zotero\zotero.exe'),
    (Join-Path $env:LOCALAPPDATA 'Zotero\zotero.exe')
  )

  $exe = $candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
  if (-not $exe) {
    throw 'Could not find zotero.exe in the standard Windows install locations. Install Zotero and open it once before running bootstrap.'
  }
  $exe
}

function Close-ZoteroProcesses {
  param(
    [int]$TimeoutSeconds = 20
  )

  $procs = Get-Process | Where-Object { $_.ProcessName -like 'zotero*' }
  foreach ($proc in $procs) {
    [void]$proc.CloseMainWindow()
  }

  $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
  do {
    Start-Sleep -Milliseconds 500
    $remaining = Get-Process | Where-Object { $_.ProcessName -like 'zotero*' }
  } while ($remaining -and (Get-Date) -lt $deadline)

  if ($remaining) {
    $ids = ($remaining | Select-Object -ExpandProperty Id) -join ', '
    throw "Zotero did not close cleanly after extension registration (PID $ids). Close Zotero and run verification scripts manually."
  }
}

function Invoke-ZoteroExtensionRegistration {
  $zoteroExe = Find-ZoteroExecutable
  Start-Process -FilePath $zoteroExe
  Start-Sleep -Seconds 10
  Close-ZoteroProcesses
}

if (-not $OneDriveRoot) {
  $OneDriveRoot = Find-DefaultOneDriveRoot
}
if (-not (Test-Path -LiteralPath $OneDriveRoot)) {
  throw "OneDrive root does not exist: $OneDriveRoot"
}

$targetDir = Join-Path $OneDriveRoot 'ZoteroSync'

if (-not (Test-Path -LiteralPath $targetDir)) {
  Invoke-RepoCommand -Command "git clone `"$RepositoryUrl`" `"$targetDir`""
} else {
  if (-not (Test-Path -LiteralPath (Join-Path $targetDir '.git'))) {
    throw "Target folder exists but is not a Git repository: $targetDir"
  }
  Invoke-RepoCommand -WorkingDirectory $targetDir -Command 'git pull --ff-only'
}

$setupScript = Join-Path $targetDir 'Apply_Zotero_OneDrive_Setup.ps1'
$verifyScript = Join-Path $targetDir 'Verify_Zotero_OneDrive_Setup.ps1'
$runtimeSmokeScript = Join-Path $targetDir 'Test_Zotero_Runtime_Smoke.ps1'
$acceptanceScript = Join-Path $targetDir 'Test_ZoteroSync_Acceptance_Precheck.ps1'

foreach ($path in @($setupScript, $verifyScript, $runtimeSmokeScript, $acceptanceScript)) {
  if (-not (Test-Path -LiteralPath $path)) {
    throw "Missing expected script after clone/pull: $path"
  }
}

Close-ZoteroProcesses

& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $setupScript
if ($LASTEXITCODE -ne 0) {
  throw 'Apply_Zotero_OneDrive_Setup.ps1 failed.'
}

Invoke-ZoteroExtensionRegistration

& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $verifyScript
if ($LASTEXITCODE -ne 0) {
  throw 'Verify_Zotero_OneDrive_Setup.ps1 failed.'
}

if (-not $SkipRuntimeChecks) {
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $runtimeSmokeScript
  if ($LASTEXITCODE -ne 0) {
    throw 'Test_Zotero_Runtime_Smoke.ps1 failed.'
  }

  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $acceptanceScript -ComputerRole $ComputerRole
  if ($LASTEXITCODE -ne 0) {
    throw 'Test_ZoteroSync_Acceptance_Precheck.ps1 failed.'
  }
}

[PSCustomObject]@{
  ZoteroSyncDirectory = $targetDir
  RepositoryUrl = $RepositoryUrl
  ComputerRole = $ComputerRole
  RuntimeChecksSkipped = [bool]$SkipRuntimeChecks
} | Format-List

Write-Host 'ZoteroSync bootstrap completed.'
