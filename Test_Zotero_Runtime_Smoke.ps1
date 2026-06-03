$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$modulePath = Join-Path $scriptDir 'scripts\ZoteroSyncSetup.psm1'
Import-Module $modulePath -Force

$settingsPath = Join-Path $scriptDir 'zotero-onedrive-settings.json'
if (-not (Test-Path -LiteralPath $settingsPath)) {
  throw "Missing settings file: $settingsPath"
}

$settings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
$profileDir = Find-ZoteroProfileDirectory
$baseDir = Join-Path $scriptDir $settings.linkedPdfFolderName
$status = Get-ZoteroSyncStatus -ProfileDir $profileDir -LinkedAttachmentBaseDirectory $baseDir -AddonId 'zotmoov@wileyy.com'

if (-not $status.PluginFileExists) {
  throw "ZotMoov XPI is missing: $($status.PluginPath)"
}
if (-not ($status.AddonRegistered -and $status.AddonActive -and $status.AddonVisible -and -not $status.AddonUserDisabled -and -not $status.AddonAppDisabled)) {
  throw 'ZotMoov is not registered and enabled. Run Apply_Zotero_OneDrive_Setup.ps1, open Zotero once, close it, then run Verify_Zotero_OneDrive_Setup.ps1.'
}

$zoteroExeCandidates = @(
  'C:\Program Files\Zotero\zotero.exe',
  (Join-Path $env:LOCALAPPDATA 'Programs\Zotero\zotero.exe'),
  (Join-Path $env:LOCALAPPDATA 'Zotero\zotero.exe')
)
$zoteroExe = $zoteroExeCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $zoteroExe) {
  throw 'Could not find zotero.exe in the standard Windows install locations.'
}

$zoteroProcesses = Get-Process | Where-Object { $_.ProcessName -like 'zotero*' }
if (-not $zoteroProcesses) {
  Start-Process -FilePath $zoteroExe
}

function Invoke-ZoteroConnectorPost {
  param(
    [Parameter(Mandatory=$true)][string]$Endpoint
  )

  $url = "http://127.0.0.1:23119$Endpoint"
  $output = & curl.exe -s -i -X POST $url -H 'Content-Type: application/json' -d '{}'
  if ($LASTEXITCODE -ne 0) {
    throw "curl.exe failed for $url with exit code $LASTEXITCODE"
  }
  $text = ($output -join "`n")
  if ($text -notmatch 'HTTP/1\.0 200 OK') {
    throw "Zotero Connector endpoint did not return 200 OK for $Endpoint. Response: $text"
  }
  $jsonText = ($text -split "`n`n", 2)[1]
  if (-not $jsonText) {
    throw "Zotero Connector endpoint returned no JSON body for $Endpoint."
  }
  $jsonText | ConvertFrom-Json
}

$deadline = (Get-Date).AddSeconds(45)
$ping = $null
do {
  try {
    $ping = Invoke-ZoteroConnectorPost -Endpoint '/connector/ping'
  }
  catch {
    Start-Sleep -Seconds 2
  }
} while (-not $ping -and (Get-Date) -lt $deadline)

if (-not $ping) {
  throw 'Zotero Connector server did not become available on 127.0.0.1:23119 within 45 seconds.'
}

$selected = Invoke-ZoteroConnectorPost -Endpoint '/connector/getSelectedCollection'
$targetNames = @($selected.targets | ForEach-Object { $_.name })

if ($targetNames -notcontains 'My Library') {
  throw 'Zotero Connector targets do not include My Library.'
}
if (-not ($selected.libraryEditable -and $selected.filesEditable)) {
  throw 'The selected Zotero library is not editable or files are not editable.'
}

[PSCustomObject]@{
  ZoteroExecutable = $zoteroExe
  ZoteroVersion = $null
  ConnectorServer = 'http://127.0.0.1:23119'
  ConnectorPing = 'OK'
  SelectedLibrary = $selected.libraryName
  SelectedCollection = $selected.name
  TargetCount = $targetNames.Count
  ZotMoovVersion = $status.AddonVersion
  LinkedAttachmentBaseDirectory = $baseDir
} | Format-List

Write-Host 'Zotero runtime smoke test passed.'
