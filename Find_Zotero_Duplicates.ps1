param(
  [string]$LinkedPdfDirectory = '',
  [string]$ZoteroSqlitePath = '',
  [string]$CollectionName = '',
  [int]$CollectionID = 0,
  [string]$PythonPath = '',
  [switch]$AsJson
)

$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$modulePath = Join-Path $scriptDir 'scripts\ZoteroSyncSetup.psm1'
Import-Module $modulePath -Force

if (-not $LinkedPdfDirectory) {
  $LinkedPdfDirectory = Join-Path $scriptDir 'ZoteroPapers'
}
if (-not $ZoteroSqlitePath) {
  $ZoteroSqlitePath = Join-Path $env:USERPROFILE 'Zotero\zotero.sqlite'
}

function Find-PythonExecutable {
  function Test-PythonExecutable {
    param(
      [Parameter(Mandatory=$true)][string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path)) {
      return $false
    }
    if ($Path -match '\\WindowsApps\\python3?\.exe$') {
      return $false
    }

    $oldErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = 'SilentlyContinue'
    try {
      $output = & $Path -c "import sys; print(sys.version_info[0])" 2>&1
      $exitCode = $LASTEXITCODE
    }
    catch {
      return $false
    }
    finally {
      $ErrorActionPreference = $oldErrorActionPreference
    }

    $exitCode -eq 0 -and (($output -join '') -match '^[23]$')
  }

  if ($PythonPath -and (Test-Path -LiteralPath $PythonPath)) {
    if (Test-PythonExecutable -Path $PythonPath) {
      return $PythonPath
    }
  }

  $commands = @('python.exe', 'python3.exe')
  foreach ($command in $commands) {
    $resolved = Get-Command $command -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($resolved -and (Test-PythonExecutable -Path $resolved.Source)) {
      return $resolved.Source
    }
  }

  $codexPython = Join-Path $env:USERPROFILE '.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe'
  if (Test-PythonExecutable -Path $codexPython) {
    return $codexPython
  }

  $null
}

function Get-ZoteroCollectionItems {
  param(
    [Parameter(Mandatory=$true)][string]$DatabasePath,
    [Parameter(Mandatory=$true)][string]$PythonExecutable,
    [Parameter(Mandatory=$false)][string]$Collection,
    [Parameter(Mandatory=$false)][int]$CollectionID
  )

  if (-not (Test-Path -LiteralPath $DatabasePath)) {
    return @()
  }

  $env:ZOTERO_DUP_SQLITE = $DatabasePath
  $env:ZOTERO_DUP_COLLECTION = $Collection
  $env:ZOTERO_DUP_COLLECTION_ID = [string]$CollectionID

  $python = @'
import json
import os
import sqlite3

db_path = os.environ["ZOTERO_DUP_SQLITE"]
collection_name = os.environ.get("ZOTERO_DUP_COLLECTION", "")
collection_id = int(os.environ.get("ZOTERO_DUP_COLLECTION_ID", "0") or "0")

conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True)
conn.row_factory = sqlite3.Row

where = ""
params = []
if collection_id:
    where = "where c.collectionID = ?"
    params.append(collection_id)
elif collection_name:
    where = "where c.collectionName = ?"
    params.append(collection_name)

rows = conn.execute(f"""
select c.collectionName,
       i.itemID,
       i.key,
       max(case when f.fieldName='title' then v.value end) as Title,
       max(case when f.fieldName='DOI' then v.value end) as DOI,
       max(case when f.fieldName='url' then v.value end) as Url,
       coalesce((
         select ia.path
         from itemAttachments ia
         where ia.parentItemID = i.itemID
         order by ia.itemID
         limit 1
       ), iaSelf.path) as AttachmentPath,
       (
         select count(*)
         from itemCreators ic
         where ic.itemID = i.itemID
       ) as CreatorCount
from collections c
join collectionItems ci on ci.collectionID = c.collectionID
join items i on i.itemID = ci.itemID
left join itemData d on d.itemID = i.itemID
left join fields f on f.fieldID = d.fieldID
left join itemDataValues v on v.valueID = d.valueID
left join itemAttachments iaSelf on iaSelf.itemID = i.itemID
{where}
group by c.collectionName, i.itemID, i.key
order by c.collectionName, Title
""", params).fetchall()

print(json.dumps([dict(row) for row in rows], ensure_ascii=True))
conn.close()
'@

  $json = $python | & $PythonExecutable -
  if ($LASTEXITCODE -ne 0) {
    throw "Could not read Zotero SQLite database. Close Zotero and try again, or pass -PythonPath to a working Python executable."
  }

  if ([string]::IsNullOrWhiteSpace($json)) {
    return @()
  }

  @($json | ConvertFrom-Json)
}

$fileDuplicateGroups = @(Get-DuplicateFileHashGroups -Path $LinkedPdfDirectory -Filter '*.pdf')
$pythonExecutable = Find-PythonExecutable
$zoteroItems = @()
$zoteroDuplicateGroups = @()

if ($pythonExecutable) {
  try {
    $zoteroItems = @(Get-ZoteroCollectionItems -DatabasePath $ZoteroSqlitePath -PythonExecutable $pythonExecutable -Collection $CollectionName -CollectionID $CollectionID)
    $zoteroDuplicateGroups = @(Find-DuplicateZoteroItemGroups -Items $zoteroItems)
  }
  catch {
    Write-Warning $_.Exception.Message
  }
} else {
  Write-Warning 'Python was not found, so Zotero item duplicate checks were skipped.'
}

$result = [PSCustomObject]@{
  LinkedPdfDirectory = $LinkedPdfDirectory
  ZoteroSqlitePath = $ZoteroSqlitePath
  CollectionName = $CollectionName
  CollectionID = $CollectionID
  DuplicatePdfHashGroups = $fileDuplicateGroups
  DuplicateZoteroItemGroups = $zoteroDuplicateGroups
}

if ($AsJson) {
  $result | ConvertTo-Json -Depth 20
} else {
  $result | Format-List
}
