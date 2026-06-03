$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$modulePath = Join-Path $scriptDir 'scripts\ZoteroSyncSetup.psm1'
Import-Module $modulePath -Force

$settingsPath = Join-Path $scriptDir 'zotero-onedrive-settings.json'
if (-not (Test-Path -LiteralPath $settingsPath)) {
  throw "Missing settings file: $settingsPath"
}

$settings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json

Test-ZoteroProcessClosed

$baseDir = Join-Path $scriptDir $settings.linkedPdfFolderName
$folderStatus = Get-LinkedPdfFolderStatus -Path $baseDir
if (-not $folderStatus.Exists) {
  throw "Could not find linked PDF folder: $baseDir"
}
$pdfCount = $folderStatus.PdfCount

$profileDir = Find-ZoteroProfileDirectory

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'

# Install ZotMoov into the active Zotero profile.
$installer = Join-Path $scriptDir $settings.zotMoov.installerRelativePath
if (-not (Test-Path -LiteralPath $installer)) {
  throw "Missing ZotMoov installer: $installer"
}

$extensionsDir = Join-Path $profileDir 'extensions'
New-Item -ItemType Directory -Path $extensionsDir -Force | Out-Null
$pluginDest = Join-Path $extensionsDir ($settings.zotMoov.pluginId + '.xpi')
if (Test-Path -LiteralPath $pluginDest) {
  Copy-Item -LiteralPath $pluginDest -Destination "$pluginDest.backup-$stamp" -Force
}
Copy-Item -LiteralPath $installer -Destination $pluginDest -Force

# Force Zotero to rescan sideloaded extensions on next launch. This prevents
# "the XPI exists but Zotero does not show the plugin" after profile migration.
Reset-ZoteroAddonCache -ProfileDir $profileDir -BackupStamp $stamp

# Write Zotero and ZotMoov preferences.
$userJs = Join-Path $profileDir 'user.js'
$preferences = Get-ZoteroSyncPreferences -Settings $settings -LinkedAttachmentBaseDirectory $baseDir
Update-ZoteroUserJs -UserJsPath $userJs -Preferences $preferences -BackupStamp $stamp

[PSCustomObject]@{
  LinkedAttachmentBaseDirectory = $baseDir
  PdfCount = $pdfCount
  ZoteroProfile = $profileDir
  ZotMoovInstalledXpi = $pluginDest
  UserJs = $userJs
  SettingsFile = $settingsPath
  NextStep = 'Open Zotero once so it can rescan extensions, then run Verify_Zotero_OneDrive_Setup.ps1.'
} | Format-List
