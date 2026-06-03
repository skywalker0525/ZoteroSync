# Zotero Automatic OneDrive Sync Design

## Goal

Configure two Windows computers so new Zotero papers added from either computer, in any My Library collection, are usable on the other computer with no per-collection manual mapping.

## Chosen Approach

Use Zotero official sync for library data, OneDrive for attachment files, and ZotMoov for automatic attachment movement. Do not replace ZotMoov with a custom plugin. ZotMoov already implements the risky Zotero-side behavior: detecting new imported attachments, moving files, and converting stored attachments into linked attachments.

## Daily User Experience

The user opens Zotero and saves papers through the Chrome Zotero Connector. The user can choose any My Library collection. ZotMoov moves supported attachment files into `ZoteroSync\ZoteroPapers`; Zotero sync handles the item and collection membership; OneDrive sync handles the actual file.

## Setup Behavior

`Bootstrap_ZoteroSync_From_GitHub.ps1` is the new-computer entry point. It clones or updates the GitHub repository under the local OneDrive root, closes Zotero if needed, runs setup, opens Zotero once so Zotero registers sideloaded extensions, closes Zotero, then runs verification and local acceptance checks.

`Apply_Zotero_OneDrive_Setup.ps1` installs ZotMoov into the active Zotero profile, writes the linked attachment base directory and ZotMoov preferences, and refreshes Zotero extension cache files so Zotero registers the plugin on next launch. It also writes extension-manager preferences to avoid sideloaded plugin auto-disable.

`Verify_Zotero_OneDrive_Setup.ps1` validates the local profile after Zotero has been opened once. It checks the PDF folder, ZotMoov XPI, `user.js`, and `extensions.json` registration state.

`Test_Zotero_Runtime_Smoke.ps1` validates the runtime path after setup. It starts Zotero if needed, pings the local Zotero Connector server, verifies that My Library is available through the Connector target list, and confirms ZotMoov is registered and enabled.

`Test_ZoteroSync_Acceptance_Precheck.ps1` records local acceptance evidence for each computer. It runs the setup verifier and runtime smoke test, records the Git commit under test, records the local PDF folder and PDF count, and writes a machine-specific JSON report under `AcceptanceReports`.

## Non-Goals

Existing standalone PDFs in OneDrive are not backfilled into Zotero automatically. Group library linked-file workflows are not the primary target. The Zotero database is not synced through OneDrive.

## Test Strategy

PowerShell tests cover the setup module's pure behavior: profile detection, managed preference replacement, addon-cache reset, addon registration parsing, empty PDF folder support, runtime smoke-test script coverage, and acceptance precheck script coverage. Runtime verification checks the real local Zotero profile and Connector server. End-to-end workflow testing requires two computers or a second configured Zotero environment.
