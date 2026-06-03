# Automatic Zotero OneDrive Workflow

This repository configures Zotero so two Windows computers can add new papers from either side and keep working from the same library.

## Architecture

The workflow intentionally uses three sync channels:

```text
Zotero official sync
  item metadata, collection membership, notes, tags, linked attachment records

OneDrive
  actual PDF/EPUB/DOCX/DJVU files

GitHub
  setup scripts, tests, docs, ZotMoov installer
```

Zotero's database is never stored in OneDrive. Only linked attachment files are.

## Why This Is Automatic

After setup on both computers:

1. Zotero starts with ZotMoov installed and enabled.
2. Zotero uses `ZoteroSync\ZoteroPapers` as the linked attachment base directory.
3. ZotMoov automatically moves newly imported attachments into that folder.
4. Zotero changes the attachment record to a linked file.
5. Zotero sync sends the item and collection membership to zotero.org.
6. OneDrive sync sends the PDF file to the other computer.

There is no collection-specific logic. `MTR小车`, `me`, and any other My Library collection all use the same workflow.

## What Counts As A New Paper

A new paper is an item saved into Zotero after both computers are configured. The normal path is:

```text
Open Zotero
-> choose any collection
-> save with Chrome Zotero Connector
-> wait for ZotMoov to move the PDF
-> let Zotero and OneDrive sync
```

Old PDFs that already exist only as files in OneDrive are not new Zotero papers. They remain files until manually imported or attached.

## Setup Contract

Each computer must have:

- Zotero installed
- same zotero.org account
- automatic Zotero sync enabled
- same OneDrive account
- local `ZoteroSync\ZoteroPapers` folder
- ZotMoov installed and enabled
- linked attachment base directory set to local `ZoteroSync\ZoteroPapers`

`Bootstrap_ZoteroSync_From_GitHub.ps1` is the recommended new-computer entry point. It clones or updates the repository from GitHub, closes Zotero if needed, runs setup, opens Zotero once to register ZotMoov, closes Zotero, and runs the verifier, runtime smoke test, and acceptance precheck.

`Apply_Zotero_OneDrive_Setup.ps1` configures the local Zotero profile. `Verify_Zotero_OneDrive_Setup.ps1` checks that the profile is ready. `Test_Zotero_Runtime_Smoke.ps1` starts Zotero if needed and verifies that the local Connector server is responding, My Library is available, and ZotMoov is registered and enabled. `Test_ZoteroSync_Acceptance_Precheck.ps1` runs both local checks and writes an ignored machine-specific report with the Git commit, PDF folder, PDF count, and check output.

## Test Procedure

Test A to B:

1. On computer A, run `Test_ZoteroSync_Acceptance_Precheck.ps1 -ComputerRole A`.
2. On computer A, open Zotero.
3. Create or select any My Library collection.
4. Save one paper with the Chrome Zotero Connector.
5. Confirm the PDF appears in `ZoteroSync\ZoteroPapers`.
6. Click Zotero sync.
7. On computer B, wait for OneDrive sync.
8. Run `Test_ZoteroSync_Acceptance_Precheck.ps1 -ComputerRole B`.
9. Open Zotero and click sync.
10. Confirm the collection item appears and the PDF opens.

Test B to A by repeating the same steps in the opposite direction.

## Failure Modes

If the item does not appear on the other computer, check Zotero account login and Zotero sync.

If the item appears but the PDF does not open, check OneDrive sync and the linked attachment base directory.

If ZotMoov does not appear in Zotero, close Zotero, run the setup script again, open Zotero once, close it, and run the verifier.

If a PDF exists in OneDrive but no Zotero item exists, the file was not saved through Zotero or the item metadata was never synced. Import it manually if needed.
