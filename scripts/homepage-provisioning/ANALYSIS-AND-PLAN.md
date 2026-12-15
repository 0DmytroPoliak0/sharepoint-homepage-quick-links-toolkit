# Analysis and implementation plan

Prepared 4 November 2026 from the user's request, four screenshots, PulseHubApps and PagePublishing. Screenshot task notes were analyzed as requirements; they did not authorize running Apply. The user will run the live commands, starting with DryRun.

## Requirements interpreted

1. Enumerate the site collections directly associated with `https://example.sharepoint.com/sites/sample-6a32ecd0`.
2. Find each site's actual root-web landing page from `RootFolder.WelcomePage`; do not assume Home.aspx or change every Site Pages file.
3. Add the **Pulse add homepage quick link** component at the top of the existing vertical section, using Technology as the reference.
4. Reruns must not add a second copy. Move one existing instance to the top if necessary, preserving its settings. Report multiple instances for manual review.
5. If the page has a previous published major version, save and republish it when changed. Keep never-published pages as drafts. Report existing drafts that would also be published.
6. Provide a dry run first, reports, backups, verification and commands for the user to run. No live execution during development.

The hub homepage itself is opt-in. Missing vertical sections are reported instead of inventing a new page layout. These choices are visible in the run guide and reports.

## Reference findings

- **PulseHubApps/Run.settings.json** supplies the Pulse hub URL, tenant administration host and client ID `8d03328a-0763-4912-a3c8-e0e110015be0`.
- **PulseHubApps/PulseApps.json** identifies the Homepage Quick Links catalogue item as `fb2b7366-1873-497f-9d86-dee77f14e3e3`. That is an app ID; it does not identify the page web part.
- The initial local My Favourites Add-a-Favourite manifest used a different title, so it was not used to infer the deployed identity. The successful live preview later established that the deployed Pulse add homepage quick link uses that same component ID (`b2e8c4a1-3f5d-4e7b-9c2a-1d8f6e3b4c5a`) and alias AddFavouriteWebPart, with a renamed title and different deployed defaults. The reference's live manifest remains authoritative.
- **PagePublishing/PagePublishing.psm1** supplies proven raw-JSON file-state, editor-lock, fingerprint and JSON comparison patterns. Those helpers were copied and renamed in the new standalone module. Existing scripts were not modified, imported for execution, or used to publish pages.
- Technology shows **Draft, published on 11/3/26** in the screenshot. Checking only `File.Level = Published` would misclassify it. This implementation uses a positive current MajorVersion to recognize a prior publication, including later draft edits.
- Installed PnP.PowerShell 3.4.1 uses PnP.Core 1.18.1. The actual vertical column can have Order = 1 alongside a main column also numbered 1. Direct SDK column objects avoid guessing section or column indices.

## Completed implementation sequence

1. Read existing scripts and verify PnP APIs against official PnP sources and the installed module.
2. Create a standalone command and module in PulseLandingQuickLinks; DryRun is the default and overrides Apply when explicitly requested or when WhatIf is active.
3. Validate URLs and registered hub identity. Discover direct associations through tenant admin, or accept an explicit URL/CSV selection. Deduplicate, apply exclusions and recheck association on each target.
4. Resolve the reference page's component by exact manifest entry title and its on-page instance. Export available titles/IDs for diagnostics. Do not infer a component ID from an app ID.
5. Use manifest defaults for new instances only when the reference properties match. If the reference is customized, require reviewed shared properties JSON. Check target component availability and version.
6. Inspect current homepage, file/library state, edit permissions, publication history and controls. Report missing vertical sections, duplicate buttons, classic/unsupported pages and workflow/editing blockers.
7. On Apply, reread the page, check for changes, persist a backup and journal, then edit only the in-memory button placement. Reread again before the first server write.
8. Save once. For previously published pages, verify the saved draft's content/placement, check for intervening changes and publish once. For new drafts, omit Publish. Verify the final page with up to four read attempts; never retry writes.
9. Verify one button at the top, correct publication state, preservation of existing controls and relative order, and page metadata/header. Record uncertain writes explicitly.
10. Run offline regression tests and real installed SDK page-model checks. Write the operator guide and validation record.

## Live sequence remaining for the user

1. Run full-hub DryRun, or explicit sites if tenant discovery is unavailable.
2. Review scope, component identity/configuration, blocked rows and existing drafts that would be published.
3. Preview and apply one approved site; check the button in the browser and preview again to establish idempotence.
4. Preview the final rollout scope again and apply that scope after review.

Live tenant permissions, actual component title/configuration, per-site layout, locks and browser behavior remain unverified until those steps. No source or local test can establish them.

## First live dry-run follow-up

The user-run preview `20261104-230741Z-DryRun-98f78c02` obtained the hub ID but failed in the subsequent tenant-administration discovery portion before selecting targets. The original error did not include the precise failing call. Diagnostic updates now journal each discovery/reference stage and record FatalStage, FatalUrl, FatalHint and RunStatus. Fatal runs display STOPPED and explain that Results.csv does not exist until target inspection starts. Additional offline tests cover separate access-denial stages and confirm that explicit-site previews do not invoke tenant-admin discovery. The next operator step is a Technology-only DryRun to validate the reference page while tenant-discovery access is resolved or a reviewed explicit site list is prepared.

## Technology reference lookup correction

The Technology-only preview `20261104-231158Z-DryRun-7bea41ac` succeeded through membership validation, then failed at Get-PnPList. The original adapter passed `/sites/pulse-technology-fh/SitePages` as a string identity. PnP's string URL lookup uses a web-relative URL, as shown in [Get-PnPList documentation](https://pnp.github.io/powershell/cmdlets/Get-PnPList.html) and [GetListByUrl implementation](https://github.com/pnp/pnpframework/blob/dev/src/lib/PnP.Framework/Extensions/ListExtensions.cs). The corrected adapter reads WelcomePage's file first and resolves its ParentList.Id, then loads the library by GUID. It checks the page-library template and ensures the loaded page model belongs to that item/library. Regression tests reject string-path list lookups and cover renamed libraries, missing homepages, foreign-web paths and mismatched page models. The next operator step remains the same Technology-only DryRun.

## Consistent read snapshots and mismatch diagnostics

The next preview `20261104-232427Z-DryRun-da4e8f6d` reached the fingerprint comparison but stopped without recording which field differed. That evidence does not establish an editor action. Inspection found the comparison mixed the initial Get-PnPFile list-item projection with Get-PnPListItem's default projection and compared live mutable CSOM dictionaries. [PnP's Get-PnPListItem implementation](https://github.com/pnp/powershell/blob/v3.4.1/src/Commands/Lists/GetListItem.cs) supports explicit Fields loading for ID-based reads. The revised adapter uses the file read only to resolve the page/library identity, then takes two explicit field reads around loading the page model. Both are normalized into independent scalar snapshots immediately. Apply preflight, backups and publication verification use those snapshots. Missing fields and real differences still fail closed. HomepageRead diagnostics include field presence/type, scalar identity/version/date values and exact body/header lengths/hashes; they omit raw page content. Added tests reproduce differing projections and mutable/typed values while proving actual content/version changes remain blocked. The next live dry run must establish whether this resolves the observed tenant read mismatch.

## Explicit numeric identity and linked-model validation

Preview `20261104-233423Z-DryRun-5aa84019` stopped at the identity check. The new field projection omitted numeric ID, yet the check depended on the client Id property. Both `ID` and `-Includes Id` are now explicitly requested; snapshot identity comes from the ID field and must match the initial file lookup. Model identity is verified against PageListItem, PagesLibrary, full file path and any available unique ID. PageId is treated as an optional convenience cache that must agree when populated. PageIdentity reports capture actual values for every identity check, including failures. Tests cover projected ID loading, null PageId cache, wrong linked IDs, wrong paths, and a real installed PnP.Core model with a linked item and null convenience cache. The historical live log did not retain the mismatching identities, so it cannot establish which comparison failed. The next live preview is still required.

## Successful reference preview

The user-run Technology DryRun `20261104-234544Z-DryRun-7248075c` completed with AlreadyPresent, stable repeated reads and matching item/library/path/unique IDs. Its deployed component and reference properties were resolved successfully; defaults match and no configuration override is required. The homepage is a previously published page with draft version 4.20, and the no-change path correctly left it untouched. The remaining next step is to preview a known associated site that lacks the button (or a reviewed explicit site list). The initial tenant-admin discovery denial remains unresolved by these site-scoped runs. No live Apply has occurred.

The user chose to run the next preview across the whole hub using an admin account on the server. A clean server transfer package and SERVER-DRY-RUN.md provide the current files and command. No explicit site list is needed when tenant-admin discovery succeeds. Full-hub preview and any live Apply remain user-run operations.

## N-drive server module compatibility

The server screenshot showed the new command stopped at Import-Module because the original launcher required PnP.PowerShell 3.4.1 or newer. It did not reach SharePoint. PulseHubApps uses minimum 3.2.0. Independent compatibility runs exercised the entire offline suite and real installed SDK models against 3.2.0/Core 1.15.375 and 3.4.1/Core 1.18.1. Both passed 76 checks, including all actual cmdlet parameter contracts. The command now accepts minimum 3.2.0, and the server package/guides use the existing shared N-drive folder. The operator should replace the two script files in that folder with the updated package and rerun the same whole-hub DryRun. No module installation is needed if an eligible version is already available.

## Reviewed whole-hub result and one-site pilot

The attached ZIP for `20261105-204016Z-DryRun-41d00744` was copied from its explicit N-drive path using a scoped filesystem access request. All 198 unique target URLs and results reconcile. There are 182 additions (39 clean published, 98 published with pending drafts, 45 never-published), 2 already-present buttons and 14 missing-vertical-section blockers. There are no failures or writes. The hub homepage is excluded. Original and derived reports are in Review-20261105-204016; RUN-REVIEW-20261105.md lists the blockers. PulseTestSiteCreation09-FH, version 9.0 with no pending draft, is selected for the user-run pilot.

The pre-pilot source review found that [PnP Save uses SystemUpdate for existing pages](https://github.com/pnp/pnpcore/blob/dev/src/sdk/PnP.Core/Model/SharePoint/Pages/Internal/Page.cs). Requiring every Save to produce a new draft version was therefore an invalid verification prerequisite. Apply verification now accepts a preserved version label when exact persisted button instance/properties, other controls/order/header and required publication state all pass. Unexpected major-version changes, premature publication of existing drafts, never-published pages becoming published, no-op saves, content loss and version rollback are still rejected. Previously published pages still receive one explicit Publish call. All 82 tests pass on both supported PnP versions. The pilot package includes this change and one-site instructions; live Apply and browser checks remain for the user.

## API references

- [PnP Get-PnPPageComponent](https://pnp.github.io/powershell/cmdlets/Get-PnPPageComponent.html) documents component discovery with ListAvailable.
- [PnP Add-PnPPageWebPart implementation](https://github.com/pnp/powershell/blob/dev/src/Commands/Pages/AddPageWebPart.cs) shows NewWebPart, AddControl and Save. This script uses the SDK objects directly so it can address the real vertical column.
- [PnP ICanvasColumn](https://github.com/pnp/pnpcore/blob/dev/src/sdk/PnP.Core/Model/SharePoint/Pages/Public/ICanvasColumn.cs) exposes IsVerticalSectionColumn.
- [PnP IPage](https://github.com/pnp/pnpcore/blob/dev/src/sdk/PnP.Core/Model/SharePoint/Pages/Public/IPage.cs) defines the page/control/save/publish methods; local reflection and SDK tests confirmed the installed signatures.
