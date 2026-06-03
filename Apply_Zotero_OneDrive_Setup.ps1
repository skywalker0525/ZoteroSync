$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$settingsPath = Join-Path $scriptDir 'zotero-onedrive-settings.json'
if (-not (Test-Path -LiteralPath $settingsPath)) {
  throw "Missing settings file: $settingsPath"
}

$settings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json

$zoteroProcesses = Get-Process | Where-Object { $_.ProcessName -like 'zotero*' }
if ($zoteroProcesses) {
  throw 'Zotero is running. Please close Zotero before configuring linked attachments.'
}

$baseDir = Join-Path $scriptDir $settings.linkedPdfFolderName
if (-not (Test-Path -LiteralPath $baseDir)) {
  throw "Could not find linked PDF folder: $baseDir"
}

$pdfCount = (Get-ChildItem -LiteralPath $baseDir -Filter '*.pdf' -File -Force -ErrorAction SilentlyContinue | Measure-Object).Count
if ($pdfCount -eq 0) {
  throw "Found $baseDir, but it contains no PDFs. Wait for OneDrive to finish syncing."
}

$profilesIni = Join-Path $env:APPDATA 'Zotero\Zotero\profiles.ini'
if (-not (Test-Path -LiteralPath $profilesIni)) {
  throw "Could not find Zotero profiles.ini at $profilesIni. Open Zotero once, close it, then run this script again."
}

$lines = Get-Content -LiteralPath $profilesIni
$profiles = @()
$current = $null

foreach ($line in $lines) {
  if ($line -match '^\[(Profile\d+)\]$') {
    if ($current) { $profiles += $current }
    $current = @{}
    continue
  }
  if ($current -and $line -match '^([^=]+)=(.*)$') {
    $current[$matches[1]] = $matches[2]
  }
}
if ($current) { $profiles += $current }

$profile = $profiles | Where-Object { $_['Default'] -eq '1' } | Select-Object -First 1
if (-not $profile) {
  $profile = $profiles | Select-Object -First 1
}
if (-not $profile -or -not $profile['Path']) {
  throw 'Could not determine Zotero profile path from profiles.ini.'
}

if ($profile['IsRelative'] -eq '1') {
  $profileDir = Join-Path (Join-Path $env:APPDATA 'Zotero\Zotero') $profile['Path']
} else {
  $profileDir = $profile['Path']
}

if (-not (Test-Path -LiteralPath $profileDir)) {
  throw "Zotero profile directory does not exist: $profileDir"
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'

# 5. Install ZotMoov into the active Zotero profile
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

# 6. Write Zotero and ZotMoov preferences
$userJs = Join-Path $profileDir 'user.js'
if (Test-Path -LiteralPath $userJs) {
  Copy-Item -LiteralPath $userJs -Destination "$userJs.backup-zotero-onedrive-$stamp" -Force
}

function New-UserPrefLine {
  param(
    [Parameter(Mandatory=$true)][string]$Name,
    [Parameter(Mandatory=$true)]$Value
  )

  if ($Value -is [bool]) {
    $formatted = $Value.ToString().ToLowerInvariant()
  } elseif ($Value -is [int] -or $Value -is [long] -or $Value -is [double]) {
    $formatted = [string]$Value
  } else {
    $escaped = ([string]$Value).Replace('\', '\\').Replace('"', '\"')
    $formatted = "`"$escaped`""
  }

  "user_pref(`"$Name`", $formatted);"
}

$prefLines = @()
$prefLines += New-UserPrefLine -Name $settings.zoteroPreference.preferenceName -Value $baseDir

foreach ($prop in $settings.zotMoov.preferences.PSObject.Properties) {
  $value = $prop.Value
  if ($prop.Name -in @('extensions.zotmoov.dst_dir', 'extensions.zotmoov.attach_search_dir')) {
    $value = $baseDir
  }
  $prefLines += New-UserPrefLine -Name $prop.Name -Value $value
}

$userLines = @()
if (Test-Path -LiteralPath $userJs) {
  $userLines = Get-Content -LiteralPath $userJs | Where-Object {
    $_ -notmatch 'extensions\.zotero\.baseAttachmentPath' -and
    $_ -notmatch 'extensions\.zotmoov\.'
  }
}

$userLines + $prefLines | Set-Content -LiteralPath $userJs -Encoding UTF8

[PSCustomObject]@{
  LinkedAttachmentBaseDirectory = $baseDir
  PdfCount = $pdfCount
  ZoteroProfile = $profileDir
  ZotMoovInstalledXpi = $pluginDest
  UserJs = $userJs
  SettingsFile = $settingsPath
} | Format-List
