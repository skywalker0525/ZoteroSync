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
$status = Get-ZoteroSyncStatus -ProfileDir $profileDir -LinkedAttachmentBaseDirectory $baseDir -AddonId $settings.zotMoov.pluginId

$pdfCount = 0
if (Test-Path -LiteralPath $baseDir) {
  $pdfCount = (Get-ChildItem -LiteralPath $baseDir -Filter '*.pdf' -File -Force -ErrorAction SilentlyContinue | Measure-Object).Count
}

$checks = [ordered]@{
  LinkedAttachmentBaseDirectoryExists = $status.LinkedAttachmentBaseDirectoryExists
  PluginFileExists = $status.PluginFileExists
  UserJsExists = $status.UserJsExists
  HasBasePathPreference = ($status.BasePathPreferenceLines -eq 1)
  HasZotMoovPreferences = ($status.ZotMoovPreferenceLines -ge 8)
  AddonRegistered = $status.AddonRegistered
  AddonActive = $status.AddonActive
  AddonVisible = $status.AddonVisible
  AddonNotUserDisabled = ($status.AddonUserDisabled -eq $false)
  AddonNotAppDisabled = ($status.AddonAppDisabled -eq $false)
}

$failed = @($checks.GetEnumerator() | Where-Object { -not $_.Value })

[PSCustomObject]@{
  ProfileDir = $status.ProfileDir
  LinkedAttachmentBaseDirectory = $status.LinkedAttachmentBaseDirectory
  PdfCount = $pdfCount
  ZotMoovVersion = $status.AddonVersion
  Checks = $checks
} | Format-List

if ($failed.Count -gt 0) {
  $names = ($failed | ForEach-Object { $_.Key }) -join ', '
  throw "Zotero OneDrive setup is incomplete. Failed checks: $names. If AddonRegistered is false, open Zotero once, close it, and run this verifier again."
}

Write-Host 'Zotero OneDrive setup verification passed.'
