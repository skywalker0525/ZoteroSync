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

function Get-DuplicateFileHashGroups {
  param(
    [Parameter(Mandatory=$true)][string]$Path,
    [Parameter(Mandatory=$false)][string]$Filter = '*.pdf'
  )

  if (-not (Test-Path -LiteralPath $Path)) {
    throw "Folder does not exist: $Path"
  }

  $fileHashes = Get-ChildItem -LiteralPath $Path -Filter $Filter -File -Force -ErrorAction SilentlyContinue | ForEach-Object {
    $hash = Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256
    [PSCustomObject]@{
      Hash = $hash.Hash
      Name = $_.Name
      FullName = $_.FullName
      Length = $_.Length
    }
  }

  $fileHashes | Group-Object Hash | Where-Object { $_.Count -gt 1 } | ForEach-Object {
    [PSCustomObject]@{
      Hash = $_.Name
      Count = $_.Count
      Files = @($_.Group | Sort-Object Name)
    }
  }
}

function Get-ZoteroDuplicateItemKey {
  param(
    [Parameter(Mandatory=$true)]$Item
  )

  $attachmentPath = [string](Get-FirstValue -Value $Item.AttachmentPath)
  if (-not [string]::IsNullOrWhiteSpace($attachmentPath)) {
    return 'attachment:' + $attachmentPath.Trim().ToLowerInvariant()
  }

  $doi = [string](Get-FirstValue -Value $Item.DOI)
  if (-not [string]::IsNullOrWhiteSpace($doi)) {
    return 'doi:' + $doi.Trim().ToLowerInvariant()
  }

  $title = [string](Get-FirstValue -Value $Item.Title)
  if (-not [string]::IsNullOrWhiteSpace($title)) {
    $normalizedTitle = ($title.Trim().ToLowerInvariant() -replace '[^a-z0-9]+', ' ')
    return 'title:' + ($normalizedTitle -replace '\s+', ' ').Trim()
  }

  ''
}

function Get-FirstValue {
  param(
    [Parameter(Mandatory=$false)]$Value
  )

  @($Value | Where-Object { $null -ne $_ } | Select-Object -First 1)[0]
}

function Get-ZoteroItemMetadataScore {
  param(
    [Parameter(Mandatory=$true)]$Item
  )

  $score = 0
  if (-not [string]::IsNullOrWhiteSpace([string](Get-FirstValue -Value $Item.DOI))) {
    $score += 10000
  }
  if (-not [string]::IsNullOrWhiteSpace([string](Get-FirstValue -Value $Item.Url))) {
    $score += 5000
  }
  $score += ([string](Get-FirstValue -Value $Item.Title)).Length

  $creatorCount = Get-FirstValue -Value $Item.CreatorCount
  if ($null -ne $creatorCount) {
    $parsedCreatorCount = 0
    if ([int]::TryParse([string]$creatorCount, [ref]$parsedCreatorCount)) {
      $score += ($parsedCreatorCount * 100)
    }
  }

  $score
}

function Find-DuplicateZoteroItemGroups {
  param(
    [Parameter(Mandatory=$true)]$Items
  )

  $flatItems = @($Items) | ForEach-Object {
    if ($_ -is [System.Array]) {
      $_
    } else {
      @($_)
    }
  }

  $keyedItems = @($flatItems) | ForEach-Object {
    $duplicateKey = Get-ZoteroDuplicateItemKey -Item $_
    if (-not [string]::IsNullOrWhiteSpace($duplicateKey)) {
      [PSCustomObject]@{
        DuplicateKey = $duplicateKey
        Item = $_
        Score = Get-ZoteroItemMetadataScore -Item $_
      }
    }
  }

  $keyedItems | Group-Object DuplicateKey | ForEach-Object {
    $distinctGroup = @($_.Group | Group-Object { $_.Item.Key } | ForEach-Object {
      $_.Group | Sort-Object @{ Expression = 'Score'; Descending = $true } | Select-Object -First 1
    })
    if ($distinctGroup.Count -ge 2) {
      $ranked = @($distinctGroup | Sort-Object @{ Expression = 'Score'; Descending = $true }, @{ Expression = { $_.Item.Key }; Descending = $false })
      $keep = $ranked | Select-Object -First 1
      $delete = @($ranked | Select-Object -Skip 1)

      [PSCustomObject]@{
        DuplicateKey = $_.Name
        Count = $distinctGroup.Count
        KeepKey = $keep.Item.Key
        DeleteKeys = @($delete | ForEach-Object { $_.Item.Key })
        Items = @($ranked | ForEach-Object { $_.Item })
      }
    }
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

function Test-ZoteroConnectorSelectedLibrary {
  param(
    [Parameter(Mandatory=$true)]$SelectedCollection
  )

  if (-not ($SelectedCollection.libraryEditable -and $SelectedCollection.filesEditable)) {
    return $false
  }

  if ($SelectedCollection.libraryID -ne 1) {
    return $false
  }

  $myLibraryTarget = @($SelectedCollection.targets) | Where-Object {
    $_.id -eq 'L1' -and $_.filesEditable -and $_.level -eq 0
  } | Select-Object -First 1

  [bool]$myLibraryTarget
}

Export-ModuleMember -Function `
  Find-ZoteroProfileDirectory, `
  Find-DuplicateZoteroItemGroups, `
  Get-DuplicateFileHashGroups, `
  Get-ZoteroAddonRegistration, `
  Get-LinkedPdfFolderStatus, `
  Get-ZoteroSyncPreferences, `
  Get-ZoteroSyncStatus, `
  New-UserPrefLine, `
  Reset-ZoteroAddonCache, `
  Test-ZoteroConnectorSelectedLibrary, `
  Test-ZoteroProcessClosed, `
  Update-ZoteroUserJs
