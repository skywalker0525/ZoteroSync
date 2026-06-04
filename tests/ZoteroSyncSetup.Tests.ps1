$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$modulePath = Join-Path $repoRoot 'scripts\ZoteroSyncSetup.psm1'
Import-Module $modulePath -Force

function Assert-True {
  param(
    [Parameter(Mandatory=$true)][bool]$Condition,
    [Parameter(Mandatory=$true)][string]$Message
  )
  if (-not $Condition) {
    throw $Message
  }
}

function Assert-Equal {
  param(
    [Parameter(Mandatory=$true)]$Actual,
    [Parameter(Mandatory=$true)]$Expected,
    [Parameter(Mandatory=$true)][string]$Message
  )
  if ($Actual -ne $Expected) {
    throw "$Message Expected=[$Expected] Actual=[$Actual]"
  }
}

function New-TestDirectory {
  $path = Join-Path ([System.IO.Path]::GetTempPath()) ('zotero-sync-test-' + [guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $path -Force | Out-Null
  $path
}

$tests = @(
  @{
    Name = 'Find-ZoteroProfileDirectory selects default relative profile'
    Run = {
      $root = New-TestDirectory
      try {
        $appData = Join-Path $root 'Roaming'
        $zoteroRoot = Join-Path $appData 'Zotero\Zotero'
        $profileDir = Join-Path $zoteroRoot 'Profiles\abc.default'
        New-Item -ItemType Directory -Path $profileDir -Force | Out-Null
        @'
[Profile0]
Name=default
IsRelative=1
Path=Profiles/abc.default
Default=1

[Profile1]
Name=other
IsRelative=1
Path=Profiles/other.default
'@ | Set-Content -LiteralPath (Join-Path $zoteroRoot 'profiles.ini') -Encoding UTF8

        $actual = Find-ZoteroProfileDirectory -AppDataRoot $appData
        Assert-Equal -Actual $actual -Expected $profileDir -Message 'Wrong profile directory.'
      }
      finally {
        Remove-Item -LiteralPath $root -Recurse -Force
      }
    }
  },
  @{
    Name = 'Update-ZoteroUserJs replaces managed preferences and preserves unrelated preferences'
    Run = {
      $root = New-TestDirectory
      try {
        $userJs = Join-Path $root 'user.js'
        @'
user_pref("extensions.zotero.baseAttachmentPath", "OLD");
user_pref("extensions.zotmoov.dst_dir", "OLD");
user_pref("extensions.unrelated.keep", true);
'@ | Set-Content -LiteralPath $userJs -Encoding UTF8

        $prefs = [ordered]@{
          'extensions.zotero.baseAttachmentPath' = 'D:\OneDrive\ZoteroSync\ZoteroPapers'
          'extensions.zotmoov.dst_dir' = 'D:\OneDrive\ZoteroSync\ZoteroPapers'
          'extensions.zotmoov.enable_automove' = $true
          'extensions.autoDisableScopes' = 0
          'extensions.enabledScopes' = 15
        }
        Update-ZoteroUserJs -UserJsPath $userJs -Preferences $prefs -BackupStamp 'test'

        $content = Get-Content -LiteralPath $userJs -Raw
        Assert-True -Condition ($content -match 'extensions\.unrelated\.keep') -Message 'Unrelated preference was not preserved.'
        Assert-True -Condition ($content -match 'extensions\.zotmoov\.enable_automove", true') -Message 'Boolean preference was not formatted correctly.'
        Assert-True -Condition ($content -match 'extensions\.autoDisableScopes", 0') -Message 'Addon auto-disable preference missing.'
        Assert-True -Condition ($content -match 'extensions\.enabledScopes", 15') -Message 'Addon enabled scopes preference missing.'
        Assert-Equal -Actual ((Select-String -LiteralPath $userJs -Pattern 'extensions\.zotmoov\.dst_dir' | Measure-Object).Count) -Expected 1 -Message 'Managed ZotMoov preference should occur once.'
        Assert-True -Condition (Test-Path -LiteralPath "$userJs.backup-zotero-onedrive-test") -Message 'Backup user.js was not created.'
      }
      finally {
        Remove-Item -LiteralPath $root -Recurse -Force
      }
    }
  },
  @{
    Name = 'Reset-ZoteroAddonCache backs up cache files for rescan'
    Run = {
      $root = New-TestDirectory
      try {
        foreach ($name in @('extensions.json','addonStartup.json.lz4','compatibility.ini')) {
          Set-Content -LiteralPath (Join-Path $root $name) -Value $name -Encoding UTF8
        }
        @'
user_pref("extensions.lastAppBuildId", "old-build");
user_pref("extensions.lastAppVersion", "old-version");
user_pref("extensions.unrelated.keep", true);
'@ | Set-Content -LiteralPath (Join-Path $root 'prefs.js') -Encoding UTF8

        Reset-ZoteroAddonCache -ProfileDir $root -BackupStamp 'test'
        foreach ($name in @('extensions.json','addonStartup.json.lz4','compatibility.ini')) {
          Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $root $name))) -Message "$name should be moved away for rescan."
          Assert-True -Condition (Test-Path -LiteralPath (Join-Path $root "$name.backup-zotero-onedrive-test")) -Message "$name backup missing."
        }

        $prefsContent = Get-Content -LiteralPath (Join-Path $root 'prefs.js') -Raw
        Assert-True -Condition ($prefsContent -notmatch 'extensions\.lastAppBuildId') -Message 'Last app build id should be removed for extension rescan.'
        Assert-True -Condition ($prefsContent -notmatch 'extensions\.lastAppVersion') -Message 'Last app version should be removed for extension rescan.'
        Assert-True -Condition ($prefsContent -match 'extensions\.unrelated\.keep') -Message 'Unrelated prefs should be preserved.'
        Assert-True -Condition (Test-Path -LiteralPath (Join-Path $root 'prefs.js.backup-zotero-onedrive-test')) -Message 'prefs.js backup missing.'
      }
      finally {
        Remove-Item -LiteralPath $root -Recurse -Force
      }
    }
  },
  @{
    Name = 'Get-ZoteroAddonRegistration reads enabled addon state'
    Run = {
      $root = New-TestDirectory
      try {
        $json = @{
          addons = @(
            @{
              id = 'zotmoov@wileyy.com'
              version = '1.2.29'
              active = $true
              visible = $true
              userDisabled = $false
              appDisabled = $false
              path = 'C:\Profile\extensions\zotmoov@wileyy.com.xpi'
            }
          )
        } | ConvertTo-Json -Depth 10
        Set-Content -LiteralPath (Join-Path $root 'extensions.json') -Value $json -Encoding UTF8

        $addon = Get-ZoteroAddonRegistration -ProfileDir $root -AddonId 'zotmoov@wileyy.com'
        Assert-True -Condition ([bool]$addon) -Message 'Addon registration was not found.'
        Assert-True -Condition $addon.Active -Message 'Addon should be active.'
        Assert-True -Condition (-not $addon.UserDisabled) -Message 'Addon should not be user disabled.'
      }
      finally {
        Remove-Item -LiteralPath $root -Recurse -Force
      }
    }
  },
  @{
    Name = 'Get-LinkedPdfFolderStatus allows an empty existing folder'
    Run = {
      $root = New-TestDirectory
      try {
        $status = Get-LinkedPdfFolderStatus -Path $root
        Assert-True -Condition $status.Exists -Message 'Folder should exist.'
        Assert-Equal -Actual $status.PdfCount -Expected 0 -Message 'Empty folder should have zero PDFs.'
      }
      finally {
        Remove-Item -LiteralPath $root -Recurse -Force
      }
    }
  },
  @{
    Name = 'Get-DuplicateFileHashGroups finds matching PDF content'
    Run = {
      $root = New-TestDirectory
      try {
        Set-Content -LiteralPath (Join-Path $root 'paper-a.pdf') -Value 'same-content' -Encoding UTF8
        Set-Content -LiteralPath (Join-Path $root 'paper-b.pdf') -Value 'same-content' -Encoding UTF8
        Set-Content -LiteralPath (Join-Path $root 'paper-c.pdf') -Value 'different-content' -Encoding UTF8

        $groups = @(Get-DuplicateFileHashGroups -Path $root -Filter '*.pdf')

        Assert-Equal -Actual $groups.Count -Expected 1 -Message 'Expected one duplicate PDF hash group.'
        Assert-Equal -Actual $groups[0].Count -Expected 2 -Message 'Duplicate group should contain two files.'
        Assert-True -Condition (($groups[0].Files | Where-Object { $_.Name -eq 'paper-a.pdf' }) -and ($groups[0].Files | Where-Object { $_.Name -eq 'paper-b.pdf' })) -Message 'Duplicate group should include both matching PDFs.'
      }
      finally {
        Remove-Item -LiteralPath $root -Recurse -Force
      }
    }
  },
  @{
    Name = 'Find-DuplicateZoteroItemGroups recommends richer metadata record'
    Run = {
      $items = @(
        [PSCustomObject]@{
          Key = 'THXMEW2A'
          Title = 'Deep learning-enhanced smart ground robotic system for automated structural damage inspection and mapping'
          DOI = '10.1016/j.autcon.2024.105951'
          Url = 'https://example.test/full'
          AttachmentPath = 'D:\OneDrive\ZoteroSync\ZoteroPapers\Ge.pdf'
          CreatorCount = @(2)
        },
        [PSCustomObject]@{
          Key = '7C28TJC9'
          Title = 'Deep learning-enhanced smart ground robotic system for automated structural damage inspection and ma'
          DOI = $null
          Url = $null
          AttachmentPath = 'D:\OneDrive\ZoteroSync\ZoteroPapers\Ge.pdf'
          CreatorCount = 2
        },
        [PSCustomObject]@{
          Key = 'YBJ7MMZW'
          Title = 'Parallel OctoMapping: A Scalable Framework for Enhanced Path Planning in Autonomous Navigation'
          DOI = $null
          Url = $null
          AttachmentPath = 'D:\OneDrive\ZoteroSync\ZoteroPapers\Mao.pdf'
          CreatorCount = 1
        }
      )

      $groups = @(Find-DuplicateZoteroItemGroups -Items @(,$items))

      Assert-Equal -Actual $groups.Count -Expected 1 -Message 'Expected one duplicate Zotero item group.'
      Assert-Equal -Actual $groups[0].KeepKey -Expected 'THXMEW2A' -Message 'Richer metadata item should be kept.'
      Assert-True -Condition ($groups[0].DeleteKeys -contains '7C28TJC9') -Message 'Sparse duplicate should be marked for deletion.'
    }
  },
  @{
    Name = 'Find-DuplicateZoteroItemGroups ignores same item in multiple collections'
    Run = {
      $items = @(
        [PSCustomObject]@{
          Key = 'HEIJEL6E'
          Title = 'Event-Based Vision: A Survey'
          DOI = '10.1109/TPAMI.2020.3008413'
          Url = 'https://example.test/event'
          AttachmentPath = 'storage:Gallego et al. - 2022 - Event-Based Vision A Survey.pdf'
          CreatorCount = 11
          CollectionName = 'underwater apriltag'
        },
        [PSCustomObject]@{
          Key = 'HEIJEL6E'
          Title = 'Event-Based Vision: A Survey'
          DOI = '10.1109/TPAMI.2020.3008413'
          Url = 'https://example.test/event'
          AttachmentPath = 'storage:Gallego et al. - 2022 - Event-Based Vision A Survey.pdf'
          CreatorCount = 11
          CollectionName = 'event camera'
        }
      )

      $groups = @(Find-DuplicateZoteroItemGroups -Items $items)

      Assert-Equal -Actual $groups.Count -Expected 0 -Message 'A single item in multiple collections should not be a duplicate.'
    }
  },
  @{
    Name = 'Duplicate finder script reports file and Zotero item duplicate checks'
    Run = {
      $scriptPath = Join-Path $repoRoot 'Find_Zotero_Duplicates.ps1'
      Assert-True -Condition (Test-Path -LiteralPath $scriptPath) -Message 'Duplicate finder script is missing.'
      $content = Get-Content -LiteralPath $scriptPath -Raw
      Assert-True -Condition ($content -match 'Get-DuplicateFileHashGroups') -Message 'Duplicate finder must check linked PDF file hashes.'
      Assert-True -Condition ($content -match 'Find-DuplicateZoteroItemGroups') -Message 'Duplicate finder must check duplicate Zotero items.'
      Assert-True -Condition ($content -match 'zotero\.sqlite') -Message 'Duplicate finder must document or use the local Zotero database path.'
      Assert-True -Condition ($content -match 'CollectionID') -Message 'Duplicate finder must support stable collection ID checks.'
      Assert-True -Condition ($content -match 'iaSelf\.path') -Message 'Duplicate finder must read standalone attachment paths.'

      $root = New-TestDirectory
      try {
        Set-Content -LiteralPath (Join-Path $root 'paper-a.pdf') -Value 'same-content' -Encoding UTF8
        Set-Content -LiteralPath (Join-Path $root 'paper-b.pdf') -Value 'same-content' -Encoding UTF8
        $missingDb = Join-Path $root 'missing-zotero.sqlite'

        $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -LinkedPdfDirectory $root -ZoteroSqlitePath $missingDb -AsJson
        if ($LASTEXITCODE -ne 0) {
          throw "Duplicate finder script failed with exit code $LASTEXITCODE"
        }

        $json = ($output -join "`n") | ConvertFrom-Json
        Assert-Equal -Actual @($json.DuplicatePdfHashGroups).Count -Expected 1 -Message 'Duplicate finder should report one PDF hash duplicate group.'
      }
      finally {
        Remove-Item -LiteralPath $root -Recurse -Force
      }
    }
  },
  @{
    Name = 'Test-ZoteroConnectorSelectedLibrary accepts localized My Library target'
    Run = {
      $selected = [PSCustomObject]@{
        libraryID = 1
        libraryName = '我的文库'
        libraryEditable = $true
        filesEditable = $true
        targets = @(
          [PSCustomObject]@{
            id = 'L1'
            name = '我的文库'
            filesEditable = $true
            level = 0
          },
          [PSCustomObject]@{
            id = 'C15'
            name = 'MTR小车'
            filesEditable = $true
            level = 1
          }
        )
      }

      Assert-True -Condition (Test-ZoteroConnectorSelectedLibrary -SelectedCollection $selected) -Message 'Localized My Library target should be accepted.'
    }
  },
  @{
    Name = 'Test-ZoteroConnectorSelectedLibrary rejects group library selection'
    Run = {
      $selected = [PSCustomObject]@{
        libraryID = 2
        libraryName = 'ICORR_2025'
        libraryEditable = $true
        filesEditable = $true
        targets = @(
          [PSCustomObject]@{
            id = 'L1'
            name = '我的文库'
            filesEditable = $true
            level = 0
          },
          [PSCustomObject]@{
            id = 'L2'
            name = 'ICORR_2025'
            filesEditable = $true
            level = 0
          }
        )
      }

      Assert-True -Condition (-not (Test-ZoteroConnectorSelectedLibrary -SelectedCollection $selected)) -Message 'Group library selection should be rejected.'
    }
  },
  @{
    Name = 'Runtime smoke test script checks Zotero connector and ZotMoov registration'
    Run = {
      $scriptPath = Join-Path $repoRoot 'Test_Zotero_Runtime_Smoke.ps1'
      Assert-True -Condition (Test-Path -LiteralPath $scriptPath) -Message 'Runtime smoke test script is missing.'
      $content = Get-Content -LiteralPath $scriptPath -Raw
      Assert-True -Condition ($content -match '/connector/ping') -Message 'Runtime smoke test must ping Zotero Connector server.'
      Assert-True -Condition ($content -match '/connector/getSelectedCollection') -Message 'Runtime smoke test must inspect selected collection targets.'
      Assert-True -Condition ($content -match 'zotmoov@wileyy\.com') -Message 'Runtime smoke test must verify ZotMoov registration.'
      Assert-True -Condition ($content -match 'Test-ZoteroConnectorSelectedLibrary') -Message 'Runtime smoke test must use locale-independent My Library validation.'
      Assert-True -Condition ($content -notmatch "targetNames\s*=|targetNames\s+-notcontains\s+'My Library'") -Message 'Runtime smoke test must not hard-code English target names.'
    }
  },
  @{
    Name = 'Acceptance precheck script records local readiness without tracking reports'
    Run = {
      $scriptPath = Join-Path $repoRoot 'Test_ZoteroSync_Acceptance_Precheck.ps1'
      Assert-True -Condition (Test-Path -LiteralPath $scriptPath) -Message 'Acceptance precheck script is missing.'
      $content = Get-Content -LiteralPath $scriptPath -Raw
      Assert-True -Condition ($content -match 'Verify_Zotero_OneDrive_Setup\.ps1') -Message 'Acceptance precheck must run setup verifier.'
      Assert-True -Condition ($content -match 'Test_Zotero_Runtime_Smoke\.ps1') -Message 'Acceptance precheck must run runtime smoke test.'
      Assert-True -Condition ($content -match 'git rev-parse HEAD') -Message 'Acceptance precheck must record the Git commit under test.'
      Assert-True -Condition ($content -notmatch '\(& git status --short\)\.Trim\(\)') -Message 'Acceptance precheck must handle an empty git status output.'
      Assert-True -Condition ($content -match 'AcceptanceReports') -Message 'Acceptance precheck must write a local report.'

      $gitignore = Get-Content -LiteralPath (Join-Path $repoRoot '.gitignore') -Raw
      Assert-True -Condition ($gitignore -match 'AcceptanceReports/') -Message 'Acceptance reports must be ignored by Git.'
    }
  },
  @{
    Name = 'GitHub bootstrap script clones or updates the repo and runs local checks'
    Run = {
      $scriptPath = Join-Path $repoRoot 'Bootstrap_ZoteroSync_From_GitHub.ps1'
      Assert-True -Condition (Test-Path -LiteralPath $scriptPath) -Message 'GitHub bootstrap script is missing.'
      $content = Get-Content -LiteralPath $scriptPath -Raw
      Assert-True -Condition ($content -match 'https://github\.com/skywalker0525/ZoteroSync\.git') -Message 'Bootstrap script must use the ZoteroSync GitHub remote.'
      Assert-True -Condition ($content -match 'git clone') -Message 'Bootstrap script must clone the repo when missing.'
      Assert-True -Condition ($content -match 'git pull') -Message 'Bootstrap script must update the repo when present.'
      Assert-True -Condition ($content -match 'Apply_Zotero_OneDrive_Setup\.ps1') -Message 'Bootstrap script must run setup.'
      Assert-True -Condition ($content -match 'Verify_Zotero_OneDrive_Setup\.ps1') -Message 'Bootstrap script must run verifier.'
      Assert-True -Condition ($content -match 'Test_Zotero_Runtime_Smoke\.ps1') -Message 'Bootstrap script must run runtime smoke test.'
      Assert-True -Condition ($content -match 'Test_ZoteroSync_Acceptance_Precheck\.ps1') -Message 'Bootstrap script must run acceptance precheck.'
      Assert-True -Condition ($content -notmatch 'Read-Host') -Message 'Bootstrap script should not require an interactive prompt.'
    }
  }
)

$passed = 0
foreach ($test in $tests) {
  & $test.Run
  Write-Host "PASS $($test.Name)"
  $passed++
}

Write-Host "All $passed tests passed."
