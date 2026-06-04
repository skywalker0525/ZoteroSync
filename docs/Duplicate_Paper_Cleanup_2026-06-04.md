# Duplicate Paper Cleanup - 2026-06-04

This note records the duplicate-paper cleanup performed on this computer.

Re-run duplicate checks with:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\Find_Zotero_Duplicates.ps1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\Find_Zotero_Duplicates.ps1" -CollectionID 15
```

## File-Level Duplicate Removed

The following two PDFs in `ZoteroPapers` had the same SHA256 hash:

```text
68CA548A0D6510B394537F67ECC22632C7F2E5A8C970291D0996D6313AA90E39
```

Kept:

```text
ZoteroPapers\MEAM5100_24C_Lab3.pdf
```

Deleted from OneDrive-linked storage:

```text
ZoteroPapers\MEAM5100_24C_Lab3-2.pdf
```

Zotero record follow-up:

| Action | Key | Path |
| --- | --- | --- |
| Keep | `5135HIRG` | `attachments:MEAM5100_24C_Lab3.pdf` |
| Delete in Zotero UI if still visible | `JMO21RN9` | `attachments:MEAM5100_24C_Lab3-2.pdf` |

PDF files remain ignored by Git and synced by OneDrive.

## MTR Collection Duplicates

The `MTR小车` Zotero collection contains duplicate Zotero items that point to the same linked PDF files. A collection-only scan reports these internal duplicates:

Keep these richer metadata records:

| Key | Title | Why keep |
| --- | --- | --- |
| `THXMEW2A` | Deep learning-enhanced smart ground robotic system for automated structural damage inspection and mapping | Has DOI, URL, full title, and full creator names. |
| `UXKEF8HD` | SLAM-centric visual inspection of civil infrastructure | Has DOI, URL, and full creator names. |

Delete these duplicate Zotero items from Zotero itself:

| Key | Title | Why delete |
| --- | --- | --- |
| `7C28TJC9` | Deep learning-enhanced smart ground robotic system for automated structural damage inspection and ma | Truncated title, missing DOI/URL, incomplete creator metadata. |
| `VXCCIGQW` | SLAM-centric visual inspection of civil infrastructure | Missing DOI/URL and incomplete creator metadata. |

Both duplicate records share the same linked PDF files as the richer records, so no additional PDF file should be deleted for these two Zotero item duplicates.

A full-library scan also reports these cross-collection duplicates involving `MTR小车` records:

| Keep key | Delete key | Duplicate linked PDF |
| --- | --- | --- |
| `QN8GRJUU` | `5QBF57KF` | `Nguyen 等 - 2025 - Integration of a Gripper-Equipped Humanoid Social Robot for EEG-Monitored Action Observation Paradig 1.pdf` |
| `MKY8ZR66` | `YBJ7MMZW` | `Mao 等 - 2026 - Parallel OctoMapping A Scalable Framework for Enhanced Path Planning in Autonomous Navigation.pdf` |

The full-library scan also reports one duplicate pair in `Exported Items`:

| Keep key | Delete key | Duplicate attachment |
| --- | --- | --- |
| `H6GEJQI5` | `SKJC36UE` | `storage:Sobrepera et al. - 2021 - The design of Lil'Flo, a socially assistive robot for upper extremity motor assessment and rehabilit.pdf` |

Do not edit `zotero.sqlite` directly to remove them. Zotero's own documentation recommends treating the SQLite database as read-only outside Zotero, because direct writes bypass Zotero validation and sync handling: <https://www.zotero.org/support/dev/client_coding/direct_sqlite_database_access>.
