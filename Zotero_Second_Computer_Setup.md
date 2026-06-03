# Zotero + OneDrive + ZotMoov Setup

This is the single setup guide for this Zotero sync workflow.

Give Codex this instruction on another Windows computer:

```text
Please read OneDrive\ZoteroSync\Zotero_Second_Computer_Setup.md and run the setup described there.
```

If Codex cannot find the file, give it the full local OneDrive path to this file.

## Goal

Use Zotero official sync for library data and OneDrive for PDF files.

Chrome Connector workflow after setup:

```text
Chrome Zotero Connector saves paper
-> Zotero receives the item and stored PDF
-> ZotMoov moves the PDF into OneDrive
-> Zotero changes the attachment into a linked file
-> OneDrive syncs the PDF to other computers
```

## OneDrive Folder Layout

Everything for this workflow lives in one standalone OneDrive folder:

```text
OneDrive
└─ ZoteroSync
   ├─ ZoteroPapers
   ├─ installers
   │  └─ zotmoov-1.2.29-fx.xpi
   ├─ Apply_Zotero_OneDrive_Setup.ps1
   ├─ zotero-onedrive-settings.json
   └─ Zotero_Second_Computer_Setup.md
```

The PDF folder is:

```text
D:\OneDrive - The University of Hong Kong - Connect\ZoteroSync\ZoteroPapers
```

On another computer, the OneDrive root may be different, but the relative folder should still be:

```text
ZoteroSync\ZoteroPapers
```

## First Computer State

This computer has already been configured.

```text
Zotero data directory:
C:\Users\ROG\Zotero

Zotero profile:
C:\Users\ROG\AppData\Roaming\Zotero\Zotero\Profiles\9mp735jv.default

Zotero linked attachment base directory:
D:\OneDrive - The University of Hong Kong - Connect\ZoteroSync\ZoteroPapers

ZotMoov plugin:
C:\Users\ROG\AppData\Roaming\Zotero\Zotero\Profiles\9mp735jv.default\extensions\zotmoov@wileyy.com.xpi
```

ZotMoov is configured to:

- automatically move imported attachments
- use move mode, not copy mode
- move files into `ZoteroSync\ZoteroPapers`
- process `pdf`, `epub`, `docx`, and `djvu`
- tag moved attachments with `zotmoov`

## Important Rules

- Keep Zotero open when using the Chrome Connector if you want ZotMoov to move PDFs automatically.
- Do not put `zotero.sqlite` into OneDrive.
- Do not sync the whole Zotero data directory through OneDrive.
- Do not set the base directory to `Attachments\ZoteroStorage`.
- Do not set the base directory to `Attachments\ZoteroPapers`.
- The final PDF folder is `ZoteroSync\ZoteroPapers`.

## Setup On Another Computer

1. Let OneDrive finish syncing the whole `ZoteroSync` folder.
2. Install or open Zotero once, then close Zotero.
3. Run this script from PowerShell:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<LOCAL_ONEDRIVE_ROOT>\ZoteroSync\Apply_Zotero_OneDrive_Setup.ps1"
```

Example if the OneDrive path matches the first computer:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "D:\OneDrive - The University of Hong Kong - Connect\ZoteroSync\Apply_Zotero_OneDrive_Setup.ps1"
```

The script does the following:

- reads `zotero-onedrive-settings.json`
- confirms `ZoteroPapers` exists and has PDFs
- finds the active Zotero profile
- installs ZotMoov from `installers\zotmoov-1.2.29-fx.xpi`
- writes Zotero linked attachment and ZotMoov preferences into `user.js`
- backs up any existing `user.js`

4. Open Zotero.
5. Log in to the same zotero.org account.
6. Enable Zotero automatic sync for library data.
7. Confirm ZotMoov appears in Zotero plugins or settings.
8. Test by saving one paper with the Chrome Connector while Zotero is open.

## Expected Result

After saving a paper with the Chrome Connector:

- Zotero creates the paper item.
- ZotMoov moves the PDF into `ZoteroSync\ZoteroPapers`.
- The attachment becomes a linked attachment.
- OneDrive syncs the PDF to the other computer.
- Zotero syncs the item metadata through zotero.org.

## Verify On This Computer

Check ZotMoov is installed:

```powershell
Test-Path -LiteralPath "$env:APPDATA\Zotero\Zotero\Profiles\9mp735jv.default\extensions\zotmoov@wileyy.com.xpi"
```

Check the preferences:

```powershell
Select-String -LiteralPath "$env:APPDATA\Zotero\Zotero\Profiles\9mp735jv.default\user.js" -Pattern 'baseAttachmentPath|zotmoov'
```

Check the OneDrive PDF folder:

```powershell
Get-ChildItem -LiteralPath "<LOCAL_ONEDRIVE_ROOT>\ZoteroSync\ZoteroPapers" -Filter '*.pdf' | Measure-Object
```

## If Chrome Connector Saves But PDF Does Not Move

Check these first:

1. Zotero was open when Chrome Connector saved the paper.
2. ZotMoov is enabled in Zotero's plugin list.
3. ZotMoov destination directory is `ZoteroSync\ZoteroPapers`.
4. The item is in My Library, not a group library.
5. The attachment file extension is one of `pdf`, `epub`, `docx`, or `djvu`.

ZotMoov works on personal-library linked files. Zotero group libraries do not support linked files in the same way.

## Files In This Folder

`zotero-onedrive-settings.json`

Machine-readable settings for Codex and the setup script.

`Apply_Zotero_OneDrive_Setup.ps1`

PowerShell script that installs ZotMoov and writes Zotero preferences.

`installers\zotmoov-1.2.29-fx.xpi`

ZotMoov plugin installer downloaded from the ZotMoov GitHub release.

`ZoteroPapers`

The actual OneDrive-synced PDF folder.

## Source Notes

Zotero's Chrome Connector saves PDFs as stored copies in Zotero's data directory by default. ZotMoov is used here because it can automatically move imported attachments into a custom folder and link them.

Relevant references:

- https://www.zotero.org/support/attaching_files
- https://github.com/wileyyugioh/zotmoov
