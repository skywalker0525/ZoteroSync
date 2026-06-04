# ZoteroSync

ZoteroSync is a Windows setup for using one Zotero library on multiple computers while storing PDFs in OneDrive.

After setup on each computer, daily use is automatic:

1. Open Zotero.
2. Save a paper with the Chrome Zotero Connector into any Zotero collection.
3. ZotMoov moves the PDF into `ZoteroSync\ZoteroPapers` and converts the attachment to a linked file.
4. Zotero syncs the item, collection membership, notes, tags, and linked-attachment record through zotero.org.
5. OneDrive syncs the actual PDF file to the other computer.

This works for new papers added on either computer. Existing PDFs that are only sitting in OneDrive are not backfilled into Zotero automatically.

## Folder Layout

```text
ZoteroSync
|-- ZoteroPapers
|-- installers
|   `-- zotmoov-1.2.29-fx.xpi
|-- scripts
|   `-- ZoteroSyncSetup.psm1
|-- tests
|   `-- ZoteroSyncSetup.Tests.ps1
|-- Apply_Zotero_OneDrive_Setup.ps1
|-- Bootstrap_ZoteroSync_From_GitHub.ps1
|-- Find_Zotero_Duplicates.ps1
|-- Test_ZoteroSync_Acceptance_Precheck.ps1
|-- Test_Zotero_Runtime_Smoke.ps1
|-- Verify_Zotero_OneDrive_Setup.ps1
|-- zotero-onedrive-settings.json
|-- Zotero_Second_Computer_Setup.md
`-- README.md
```

## What Syncs

Zotero official sync handles:

- paper items
- collection membership
- notes
- tags
- linked attachment records

OneDrive handles:

- PDF, EPUB, DOCX, and DJVU files moved into `ZoteroSync\ZoteroPapers`

GitHub handles:

- setup scripts
- documentation
- the ZotMoov installer
- test code

GitHub does not track PDFs.

## Setup On Each Computer

Recommended GitHub bootstrap path for a new computer:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Bootstrap_ZoteroSync_From_GitHub.ps1 -OneDriveRoot "<LOCAL_ONEDRIVE_ROOT>" -ComputerRole B
```

If the `ZoteroSync` folder does not exist, the bootstrap script clones `https://github.com/skywalker0525/ZoteroSync.git`. If it already exists, it pulls the latest `master`. Then it closes Zotero if needed, runs setup, opens Zotero once to register ZotMoov, runs verification, runs the runtime smoke test, and writes an acceptance precheck report.

Manual setup path:

1. Install Zotero and open it once, then close Zotero.
2. Sign in to the same OneDrive account and make sure this folder exists locally.
3. Run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<LOCAL_ONEDRIVE_ROOT>\ZoteroSync\Apply_Zotero_OneDrive_Setup.ps1"
```

4. Open Zotero once so it can rescan installed extensions.
5. Close Zotero.
6. Run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<LOCAL_ONEDRIVE_ROOT>\ZoteroSync\Verify_Zotero_OneDrive_Setup.ps1"
```

7. Run the runtime smoke test:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<LOCAL_ONEDRIVE_ROOT>\ZoteroSync\Test_Zotero_Runtime_Smoke.ps1"
```

8. Run the acceptance precheck:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<LOCAL_ONEDRIVE_ROOT>\ZoteroSync\Test_ZoteroSync_Acceptance_Precheck.ps1" -ComputerRole B
```

9. Open Zotero, sign in to the same zotero.org account, and enable automatic sync.

## Daily Use

Keep Zotero open while saving papers with the Chrome Zotero Connector.

You can save into any collection. The collection is synced by Zotero; the PDF is synced by OneDrive. There is no per-folder setup for `MTR小车`, `me`, or any other collection.

Expected flow:

```text
Chrome Connector saves paper in Zotero
-> Zotero creates the item in the selected collection
-> ZotMoov moves the PDF to ZoteroSync\ZoteroPapers
-> Zotero changes the attachment into a linked file
-> Zotero syncs item metadata and collection membership
-> OneDrive syncs the PDF file
-> the other computer sees the item and can open the PDF
```

## Verification

Run the script:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\Verify_Zotero_OneDrive_Setup.ps1"
```

It checks:

- Zotero profile detection
- `ZoteroPapers` folder
- ZotMoov XPI file
- Zotero `user.js` preferences
- ZotMoov registration in `extensions.json`
- ZotMoov enabled/visible state

Run the tests for the setup scripts:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\tests\ZoteroSyncSetup.Tests.ps1"
```

Run the runtime smoke test after Zotero has been configured:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\Test_Zotero_Runtime_Smoke.ps1"
```

The smoke test starts Zotero if needed, pings the local Zotero Connector server, confirms My Library is available, and confirms ZotMoov is registered and enabled.

Run the acceptance precheck on each computer:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\Test_ZoteroSync_Acceptance_Precheck.ps1" -ComputerRole A
```

Use `-ComputerRole B` on the other computer. The precheck runs the setup verifier and runtime smoke test, records the Git commit under test, and writes a local ignored report under `AcceptanceReports`.

## Duplicate Checks

Check linked PDFs for identical file content:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\Find_Zotero_Duplicates.ps1"
```

Without `-CollectionID`, the script scans all Zotero collection memberships and can catch duplicates that sit in different collections. Check a specific Zotero collection by stable collection ID:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\Find_Zotero_Duplicates.ps1" -CollectionID 15
```

For this library, collection ID `15` is `MTR小车`. The duplicate finder reports:

- `DuplicatePdfHashGroups`: linked PDF files with identical SHA256 hashes.
- `DuplicateZoteroItemGroups`: Zotero items that share the same linked PDF path, with `KeepKey` and `DeleteKeys` suggestions.

If the same Zotero item appears in multiple collections, it is not reported as a duplicate. Only distinct item keys are considered duplicates.

The script is read-only. It does not delete Zotero items and does not edit `zotero.sqlite`. Delete duplicate Zotero items from the Zotero UI, then sync Zotero. Linked PDFs remain ignored by Git and synced by OneDrive.

## Test The Workflow

On computer A:

1. Open Zotero.
2. Create a temporary collection such as `ZoteroSync Test`.
3. Save one paper with the Chrome Zotero Connector while Zotero is open.
4. Wait until the PDF appears in `ZoteroSync\ZoteroPapers`.
5. Click Zotero sync.

On computer B:

1. Wait for OneDrive to finish syncing.
2. Open Zotero and click sync.
3. Confirm the test collection and item appear.
4. Open the PDF from Zotero.

Repeat in the opposite direction to confirm both computers can add papers.

Before and after the manual paper-save test, run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\Test_ZoteroSync_Acceptance_Precheck.ps1" -ComputerRole A
```

Run the same command with `-ComputerRole B` on the second computer. This gives a local evidence file for each side while keeping reports out of Git.

## Important Rules

- Do not put `zotero.sqlite` in OneDrive.
- Do not sync the whole Zotero data directory through OneDrive.
- Do not commit PDFs to GitHub.
- Do not set Zotero's linked attachment base directory to `Attachments\ZoteroStorage`.
- The correct linked attachment base directory is `ZoteroSync\ZoteroPapers`.
- Linked files are intended for My Library. Group library behavior is different and should not be used as the main workflow here.

More detail is in [Zotero_Second_Computer_Setup.md](Zotero_Second_Computer_Setup.md) and [docs/Automatic_Zotero_OneDrive_Workflow.md](docs/Automatic_Zotero_OneDrive_Workflow.md).
