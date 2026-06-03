$ErrorActionPreference = 'Stop'

function Read-IniProfiles {
  param(
    [Parameter(Mandatory=$true)][string]$ProfilesIniPath
  )

  $profiles = @()
  $current = $null

  foreach ($line in (Get-Content -LiteralPath $ProfilesIniPath)) {
    if ($line -match '^\[(Profile\d+)\]$') {
      if ($current) {
        $profiles += [PSCustomObject]$current
      }
      $current = [ordered]@{}
      continue
    }

    if ($current -and $line -match '^([^=]+)=(.*)$') {
      $current[$matches[1]] = $matches[2]
    }
  }

  if ($current) {
    $profiles += [PSCustomObject]$current
  }

  $profiles
}

function Find-ZoteroProfileDirectory {
  param(
    [Parameter(Mandatory=$false)][string]$AppDataRoot = $env:APPDATA
  )

  $zoteroRoot = Join-Path $AppDataRoot 'Zotero\Zotero'
  $profilesIni = Join-Path $zoteroRoot 'profiles.ini'
  if (-not (Test-Path -LiteralPath $profilesIni)) {
    throw "Could not find Zotero profiles.ini at $profilesIni. Open Zotero once, close it, then run setup again."
  }

  $profiles = Read-IniProfiles -ProfilesIniPath $profilesIni
  $profile = $profiles | Where-Object { $_.Default -eq '1' } | Select-Object -First 1
  if (-not $profile) {
    $profile = $profiles | Select-Object -First 1
  }
  if (-not $profile -or -not $profile.Path) {
    throw 'Could not determine Zotero profile path from profiles.ini.'
  }

  if ($profile.IsRelative -eq '1') {
    $profileDir = Join-Path $zoteroRoot $profile.Path
  } else {
    $profileDir = $profile.Path
  }

  if (-not (Test-Path -LiteralPath $profileDir)) {
    throw "Zotero profile directory does not exist: $profileDir"
  }

  $profileDir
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

function Update-ZoteroUserJs {
  param(
    [Parameter(Mandatory=$true)][string]$UserJsPath,
    [Parameter(Mandatory=$true)][System.Collections.IDictionary]$Preferences,
    [Parameter(Mandatory=$true)][string]$BackupStamp
  )

  if (Test-Path -LiteralPath $UserJsPath) {
    Copy-Item -LiteralPath $UserJsPath -Destination "$UserJsPath.backup-zotero-onedrive-$BackupStamp" -Force
  }

  $managedPatterns = @(
    'extensions\.zotero\.baseAttachmentPath',
    'extensions\.zotmoov\.',
    'extensions\.autoDisableScopes',
    'extensions\.enabledScopes'
  )

  $userLines = @()
  if (Test-Path -LiteralPath $UserJsPath) {
    $userLines = Get-Content -LiteralPath $UserJsPath | Where-Object {
      $line = $_
      -not ($managedPatterns | Where-Object { $line -match $_ })
    }
  }

  $prefLines = @()
  foreach ($name in $Preferences.Keys) {
    $prefLines += New-UserPrefLine -Name $name -Value $Preferences[$name]
  }

  $userLines + $prefLines | Set-Content -LiteralPath $UserJsPath -Encoding UTF8
}

function Reset-ZoteroAddonCache {
  param(
    [Parameter(Mandatory=$true)][string]$ProfileDir,
    [Parameter(Mandatory=$true)][string]$BackupStamp
  )

  foreach ($name in @('extensions.json','addonStartup.json.lz4','compatibility.ini')) {
    $path = Join-Path $ProfileDir $name
    if (Test-Path -LiteralPath $path) {
      Move-Item -LiteralPath $path -Destination "$path.backup-zotero-onedrive-$BackupStamp" -Force
    }
  }

  $prefsJs = Join-Path $ProfileDir 'prefs.js'
  if (Test-Path -LiteralPath $prefsJs) {
    Copy-Item -LiteralPath $prefsJs -Destination "$prefsJs.backup-zotero-onedrive-$BackupStamp" -Force
    $remainingPrefs = Get-Content -LiteralPath $prefsJs | Where-Object {
      $_ -notmatch '^user_pref\("extensions\.lastApp(BuildId|Version)"'
    }
    $remainingPrefs | Set-Content -LiteralPath $prefsJs -Encoding UTF8
  }
}

function Get-ZoteroAddonRegistration {
  param(
    [Parameter(Mandatory=$true)][string]$ProfileDir,
    [Parameter(Mandatory=$true)][string]$AddonId
  )

  $extensionsJson = Join-Path $ProfileDir 'extensions.json'
  if (-not (Test-Path -LiteralPath $extensionsJson)) {
    return $null
  }

  $json = Get-Content -LiteralPath $extensionsJson -Raw | ConvertFrom-Json
  $json.addons | Where-Object { $_.id -eq $AddonId } | Select-Object -First 1
}

function Get-ZoteroSyncPreferences {
  param(
    [Parameter(Mandatory=$true)]$Settings,
    [Parameter(Mandatory=$true)][string]$LinkedAttachmentBaseDirectory
  )

  $preferences = [ordered]@{}
  $preferences[$settings.zoteroPreference.preferenceName] = $LinkedAttachmentBaseDirectory

  foreach ($prop in $Settings.zotMoov.preferences.PSObject.Properties) {
    $value = $prop.Value
    if ($prop.Name -in @('extensions.zotmoov.dst_dir', 'extensions.zotmoov.attach_search_dir')) {
      $value = $LinkedAttachmentBaseDirectory
    }
    $preferences[$prop.Name] = $value
  }

  # Ensure profile sideloaded plugins are not auto-disabled on the next Zotero launch.
  $preferences['extensions.autoDisableScopes'] = 0
  $preferences['extensions.enabledScopes'] = 15

  $preferences
}

function Get-LinkedPdfFolderStatus {
  param(
    [Parameter(Mandatory=$true)][string]$Path
  )

  $exists = Test-Path -LiteralPath $Path
  [PSCustomObject]@{
    Path = $Path
    Exists = $exists
    PdfCount = if ($exists) { (Get-ChildItem -LiteralPath $Path -Filter '*.pdf' -File -Force -ErrorAction SilentlyContinue | Measure-Object).Count } else { 0 }
  }
}

function Test-ZoteroProcessClosed {
  $zoteroProcesses = Get-Process | Where-Object { $_.ProcessName -like 'zotero*' }
  if ($zoteroProcesses) {
    $ids = ($zoteroProcesses | Select-Object -ExpandProperty Id) -join ', '
    throw "Zotero is running (PID $ids). Close Zotero before configuring linked attachments."
  }
}

function Get-ZoteroSyncStatus {
  param(
    [Parameter(Mandatory=$true)][string]$ProfileDir,
    [Parameter(Mandatory=$true)][string]$LinkedAttachmentBaseDirectory,
    [Parameter(Mandatory=$true)][string]$AddonId
  )

  $extensionsDir = Join-Path $ProfileDir 'extensions'
  $pluginXpiPath = Join-Path $extensionsDir ($AddonId + '.xpi')
  $pluginProxyPath = Join-Path $extensionsDir $AddonId
  $pluginPath = if (Test-Path -LiteralPath $pluginXpiPath) { $pluginXpiPath } else { $pluginProxyPath }
  $userJs = Join-Path $ProfileDir 'user.js'
  $addon = Get-ZoteroAddonRegistration -ProfileDir $ProfileDir -AddonId $AddonId

  [PSCustomObject]@{
    ProfileDir = $ProfileDir
    LinkedAttachmentBaseDirectory = $LinkedAttachmentBaseDirectory
    LinkedAttachmentBaseDirectoryExists = Test-Path -LiteralPath $LinkedAttachmentBaseDirectory
    PluginPath = $pluginPath
    PluginFileExists = (Test-Path -LiteralPath $pluginXpiPath) -or (Test-Path -LiteralPath $pluginProxyPath)
    PluginInstallKind = if (Test-Path -LiteralPath $pluginXpiPath) { 'xpi' } elseif (Test-Path -LiteralPath $pluginProxyPath) { 'source-proxy' } else { $null }
    UserJs = $userJs
    UserJsExists = Test-Path -LiteralPath $userJs
    BasePathPreferenceLines = if (Test-Path -LiteralPath $userJs) { (Select-String -LiteralPath $userJs -Pattern 'extensions\.zotero\.baseAttachmentPath' | Measure-Object).Count } else { 0 }
    ZotMoovPreferenceLines = if (Test-Path -LiteralPath $userJs) { (Select-String -LiteralPath $userJs -Pattern 'extensions\.zotmoov\.' | Measure-Object).Count } else { 0 }
    AddonRegistered = [bool]$addon
    AddonActive = if ($addon) { [bool]$addon.active } else { $false }
    AddonVisible = if ($addon) { [bool]$addon.visible } else { $false }
    AddonUserDisabled = if ($addon) { [bool]$addon.userDisabled } else { $null }
    AddonAppDisabled = if ($addon) { [bool]$addon.appDisabled } else { $null }
    AddonVersion = if ($addon) { $addon.version } else { $null }
  }
}

Export-ModuleMember -Function `
  Find-ZoteroProfileDirectory, `
  Get-ZoteroAddonRegistration, `
  Get-LinkedPdfFolderStatus, `
  Get-ZoteroSyncPreferences, `
  Get-ZoteroSyncStatus, `
  New-UserPrefLine, `
  Reset-ZoteroAddonCache, `
  Test-ZoteroProcessClosed, `
  Update-ZoteroUserJs
