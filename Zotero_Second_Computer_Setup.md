# Zotero + OneDrive + ZotMoov Setup

This is the setup guide for the ZoteroSync workflow on a Windows computer.

## Goal

After setup, either computer can add a new paper to any Zotero collection. The other computer will receive:

- the Zotero item and collection membership through Zotero official sync
- the PDF file through OneDrive
- a linked attachment path that resolves locally through Zotero's linked attachment base directory

Old PDFs that are already in OneDrive but are not Zotero items are not automatically imported.

## Required Accounts

Use the same accounts on both computers:

- same OneDrive account for `ZoteroSync\ZoteroPapers`
- same zotero.org account for Zotero item and collection sync

## Folder Layout

```text
OneDrive
`-- ZoteroSync
    |-- ZoteroPapers
    |-- installers
    |   `-- zotmoov-1.2.29-fx.xpi
    |-- scripts
    |   `-- ZoteroSyncSetup.psm1
    |-- tests
    |   `-- ZoteroSyncSetup.Tests.ps1
    |-- Apply_Zotero_OneDrive_Setup.ps1
    |-- Bootstrap_ZoteroSync_From_GitHub.ps1
    |-- Test_Zotero_Runtime_Smoke.ps1
    |-- Test_ZoteroSync_Acceptance_Precheck.ps1
    |-- Verify_Zotero_OneDrive_Setup.ps1
    |-- zotero-onedrive-settings.json
    |-- Zotero_Second_Computer_Setup.md
    `-- README.md
```

The local PDF folder on this computer is:

```text
D:\OneDrive - The University of Hong Kong - Connect\ZoteroSync\ZoteroPapers
```

On another computer, the OneDrive root can be different, but the relative folder should still be:

```text
ZoteroSync\ZoteroPapers
```

## What The Setup Script Does

`Apply_Zotero_OneDrive_Setup.ps1`:

- reads `zotero-onedrive-settings.json`
- finds the active Zotero profile
- confirms the local `ZoteroPapers` folder exists
- installs ZotMoov from `installers\zotmoov-1.2.29-fx.xpi`
- writes Zotero linked-attachment and ZotMoov preferences into `user.js`
- sets extension-manager preferences so sideloaded Zotero plugins are enabled
- backs up and refreshes Zotero extension registration cache so Zotero sees ZotMoov on next launch

The PDF folder is allowed to be empty. That supports a fresh setup where old PDFs are not being backfilled.

## Setup Steps

### Recommended: GitHub Bootstrap

Install Zotero and sign in to OneDrive first. Then run this from a folder that already has the repository, or from a freshly cloned copy:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\Bootstrap_ZoteroSync_From_GitHub.ps1" -OneDriveRoot "<LOCAL_ONEDRIVE_ROOT>" -ComputerRole B
```

The bootstrap script:

- clones `https://github.com/skywalker0525/ZoteroSync.git` into `<LOCAL_ONEDRIVE_ROOT>\ZoteroSync` if missing
- runs `git pull --ff-only` if the folder already exists
- closes Zotero if needed
- runs `Apply_Zotero_OneDrive_Setup.ps1`
- opens Zotero once so it registers ZotMoov
- closes Zotero
- runs verifier, runtime smoke test, and acceptance precheck

### Manual Setup

1. Let OneDrive finish syncing the whole `ZoteroSync` folder.
2. Install Zotero or open Zotero once, then close Zotero.
3. Run this script from PowerShell:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<LOCAL_ONEDRIVE_ROOT>\ZoteroSync\Apply_Zotero_OneDrive_Setup.ps1"
```

Example:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "D:\OneDrive - The University of Hong Kong - Connect\ZoteroSync\Apply_Zotero_OneDrive_Setup.ps1"
```

4. Open Zotero once. This lets Zotero rescan and register ZotMoov.
5. Close Zotero.
6. Run the verifier:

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

9. Open Zotero.
10. Log in to the same zotero.org account.
11. Enable Zotero automatic sync for library data.

## Daily Automatic Use

Keep Zotero open.

When you save a paper with the Chrome Zotero Connector:

```text
Chrome Connector saves paper
-> Zotero receives the item in the selected collection
-> ZotMoov moves the PDF into OneDrive
-> Zotero changes the attachment into a linked file
-> Zotero syncs item metadata and collection membership
-> OneDrive syncs the PDF
```

This works for any collection in My Library. It is not limited to `MTR小车`.

## Verify

Check the setup:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\Verify_Zotero_OneDrive_Setup.ps1"
```

Check the PowerShell tests:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\tests\ZoteroSyncSetup.Tests.ps1"
```

Check runtime behavior after Zotero has been configured:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\Test_Zotero_Runtime_Smoke.ps1"
```

This starts Zotero if needed, confirms the local Connector server responds, confirms My Library is available for item/file saves, and confirms ZotMoov is registered and enabled.

Create a local acceptance report:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\Test_ZoteroSync_Acceptance_Precheck.ps1" -ComputerRole B
```

Use `-ComputerRole A` on the first computer. Reports are written to `AcceptanceReports` and ignored by Git.

## If ZotMoov Does Not Appear

1. Close Zotero.
2. Run `Apply_Zotero_OneDrive_Setup.ps1` again.
3. Open Zotero once.
4. Close Zotero.
5. Run `Verify_Zotero_OneDrive_Setup.ps1`.

The setup script refreshes Zotero's extension cache. That handles the case where the XPI file exists but Zotero has not registered it.

## If A Paper Appears But The PDF Does Not Open

Check:

1. OneDrive finished syncing `ZoteroSync\ZoteroPapers`.
2. The item is in My Library, not a group library.
3. Zotero's linked attachment base directory points to local `ZoteroSync\ZoteroPapers`.
4. ZotMoov is enabled.

## If OneDrive Has PDFs But Zotero Does Not Show Items

That is expected for old standalone PDFs. OneDrive files alone do not create Zotero items.

To make Zotero show a PDF, add it as a Zotero item or linked attachment. The automatic workflow applies to new papers saved through Zotero after setup.

## Rules

- Do not put `zotero.sqlite` into OneDrive.
- Do not sync the whole Zotero data directory through OneDrive.
- Do not set the base directory to `Attachments\ZoteroStorage`.
- Do not set the base directory to `Attachments\ZoteroPapers`.
- The final PDF folder is `ZoteroSync\ZoteroPapers`.
