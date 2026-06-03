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
    Name = 'Runtime smoke test script checks Zotero connector and ZotMoov registration'
    Run = {
      $scriptPath = Join-Path $repoRoot 'Test_Zotero_Runtime_Smoke.ps1'
      Assert-True -Condition (Test-Path -LiteralPath $scriptPath) -Message 'Runtime smoke test script is missing.'
      $content = Get-Content -LiteralPath $scriptPath -Raw
      Assert-True -Condition ($content -match '/connector/ping') -Message 'Runtime smoke test must ping Zotero Connector server.'
      Assert-True -Condition ($content -match '/connector/getSelectedCollection') -Message 'Runtime smoke test must inspect selected collection targets.'
      Assert-True -Condition ($content -match 'zotmoov@wileyy\.com') -Message 'Runtime smoke test must verify ZotMoov registration.'
      Assert-True -Condition ($content -match 'My Library') -Message 'Runtime smoke test must verify My Library targets.'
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
