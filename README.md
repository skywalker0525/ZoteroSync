# ZoteroSync

ZoteroSync is the local OneDrive workflow for using Zotero on multiple Windows computers.

It combines:

- Zotero official sync for library metadata, collections, notes, tags, and linked attachment records.
- OneDrive for the actual PDF files.
- ZotMoov for automatically moving PDFs saved by the Chrome Zotero Connector into OneDrive.

## Folder Layout

```text
ZoteroSync
├─ ZoteroPapers
├─ installers
│  └─ zotmoov-1.2.29-fx.xpi
├─ Apply_Zotero_OneDrive_Setup.ps1
├─ zotero-onedrive-settings.json
├─ Zotero_Second_Computer_Setup.md
└─ README.md
```

## Current Local Paths

```text
OneDrive root:
D:\OneDrive - The University of Hong Kong - Connect

PDF folder:
D:\OneDrive - The University of Hong Kong - Connect\ZoteroSync\ZoteroPapers

Zotero data directory:
C:\Users\ROG\Zotero

Zotero profile:
C:\Users\ROG\AppData\Roaming\Zotero\Zotero\Profiles\9mp735jv.default
```

## Daily Use

Keep Zotero open when saving papers with the Chrome Zotero Connector.

Expected flow:

```text
Chrome Connector saves paper
-> Zotero creates the item and downloads the PDF
-> ZotMoov moves the PDF to ZoteroSync\ZoteroPapers
-> Zotero changes the attachment into a linked file
-> OneDrive syncs the PDF to other computers
```

## Second Computer Setup

On another Windows computer:

1. Sign in to the same OneDrive account.
2. Let the `ZoteroSync` folder finish syncing.
3. Install or open Zotero once, then close Zotero.
4. Run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<LOCAL_ONEDRIVE_ROOT>\ZoteroSync\Apply_Zotero_OneDrive_Setup.ps1"
```

Then open Zotero, sign in to the same zotero.org account, and enable automatic Zotero sync.

More detail is in `Zotero_Second_Computer_Setup.md`.

## What Git Tracks

This Git repository tracks:

- setup scripts
- settings JSON
- documentation
- the ZotMoov installer
- folder placeholders

It does not track the paper PDFs. PDFs are synced by OneDrive, not Git.

## Important Rules

- Do not put `zotero.sqlite` in OneDrive.
- Do not sync the whole Zotero data directory with OneDrive.
- Do not commit PDFs to this repository.
- Do not set Zotero's linked attachment base directory to `Attachments\ZoteroStorage`.
- The correct linked attachment base directory is `ZoteroSync\ZoteroPapers`.

## Quick Verification

Check ZotMoov settings:

```powershell
Select-String -LiteralPath "$env:APPDATA\Zotero\Zotero\Profiles\9mp735jv.default\user.js" -Pattern 'baseAttachmentPath|zotmoov'
```

Check the OneDrive PDF folder:

```powershell
Get-ChildItem -LiteralPath "<LOCAL_ONEDRIVE_ROOT>\ZoteroSync\ZoteroPapers" -Filter '*.pdf' | Measure-Object
```

After saving a paper with the Chrome Connector, the PDF should appear in `ZoteroSync\ZoteroPapers`.
