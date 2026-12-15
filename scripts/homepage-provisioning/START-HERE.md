# Add the homepage quick-link button

The **whole-hub server dry run has been reviewed** on 5 November 2026 (`20261105-204016Z-DryRun-41d00744`): 198 sites, 182 planned additions, 2 already correct, 14 missing a vertical section, and no failures. Of the planned additions, 98 would also publish existing draft edits. The Technology reference/default settings are verified. **The first pilot saved correctly but stopped on empty legacy-header normalization; diagnostics prove all 11 original controls, including Banner, are unchanged. Its explicit publication remains to be completed. Follow PILOT-RESUME.md: recovery DryRun first, then its guarded Publish command.** The original Apply must not be repeated to complete this pilot. The instructions below describe the general workflow.

Keep **Add-PulseLandingQuickLinks.ps1** and **PulseLandingQuickLinks.psm1** together. Use PowerShell 7.4+ and PnP.PowerShell 3.2.0 or later, matching PulseHubApps' minimum. Offline compatibility was checked separately with 3.2.0 and 3.4.1; the successful Technology preview used 3.4.1. The script uses the same client ID and Pulse hub as PulseHubApps.

## 1. Run the preview

Open PowerShell 7 and paste:

```powershell
Set-Location 'workspace'
.\Add-PulseLandingQuickLinks.ps1 -Mode DryRun -ForceAuthentication
```

Sign in with your authorized SharePoint account. Full-hub discovery uses the tenant administration API and requires the corresponding SharePoint admin access. Running PowerShell as Windows administrator does not grant this access.

If the run stops with **Attempted to perform an unauthorized operation**, check **FatalStage**, **FatalUrl** and **FatalHint** in Summary.json. The console prints **STOPPED**, and Journal.jsonl retains the failing command/error context. A run that stops during discovery has not inspected the target pages; Results.csv is created only once target inspection begins. For ConnectAdminSite, LookupRegisteredHub or DiscoverHubSites, confirm you signed in with an account that has active tenant-admin access. Alternatively, use the explicit-site preview below to continue validating the reference page without tenant-wide discovery. It checks only the supplied sites and does not establish full-hub coverage. See [PnP discovery permissions](https://pnp.github.io/powershell/cmdlets/Get-PnPHubSiteChild.html).

The script reads the registered **Pulse hub**, discovers its **directly associated sites**, and inspects each site's configured homepage. The hub's own homepage is excluded by default; add `-IncludeHubSite` if it should also receive the button. Subsites and sites associated through another hub are outside this selection.

The homepage file identifies its actual parent page library by GUID, so the script does not depend on an English library title or a hardcoded SitePages library URL. It verifies that the loaded modern-page model belongs to the same file and library before making any changes.

If tenant discovery is unavailable, preview specific known associated sites:

```powershell
.\Add-PulseLandingQuickLinks.ps1 -Mode DryRun -SiteUrl @(
    'https://example.sharepoint.com/sites/sample-0ccefa8c'
)
```

Technology is the reference example and should normally report **AlreadyPresent**. To exercise an actual planned addition, include a reviewed associated site whose homepage is missing the button. Specific targets still have their hub membership checked.

## 2. Review the reports

The terminal prints a unique report folder under:

```text
%LOCALAPPDATA%\PulseLandingQuickLinks\Reports\<UTC-run-id>\
```

- **Summary.json**: counts, fatal errors and how many existing drafts would be republished.
- **Sites.csv**: exact selected sites. Confirm the scope before Apply.
- **Results.csv**: homepage URL, signed-in account, planned action, publishing state and any blocker for each site.
- **Component.json**: component identity, manifest defaults, proposed properties and the reference button's properties.
- **ReferenceComponents.csv**: available component IDs and exact toolbox titles on the reference page.
- **Journal.jsonl**, **Environment.json**, **Selection.json**: progress and run context.
- **HomepageRead-*.json**: field-by-field read diagnostics. These show the requested fields, which fields were loaded, value types, versions, dates, and content lengths/hashes. Page body and header text are not copied into these diagnostic files.
- **PageIdentity-*.json**: expected and returned page item IDs, library IDs, unique IDs and paths. Identity mismatches identify the specific failed check in the terminal and reference this file.

Expected dry-run statuses are **WouldAdd**, **WouldMoveToTop** and **AlreadyPresent**. DryRun performs no saves, publications, installations, layout changes, or permission changes in SharePoint. It does write local reports. `-DryRun` and `-WhatIf` also prevent writes when Apply is specified.

**Stop here for the first run. Share Summary.json and Results.csv in this chat so we can review them.** Include Component.json if the script reports an identity or configuration problem.

**Publishing rule:** a homepage with a prior major version (`MajorVersion > 0`) is saved and republished when its button changes. This includes a page showing **Draft, published on ...**, as in your Technology screenshot. Republishing also publishes its existing draft edits. Review every row with **ExistingDraftWillBePublished = True**. A homepage that has never had a major version stays an unpublished draft. An already-correct button causes no save or publication.

If the reference web-part title differs, inspect ReferenceComponents.csv and rerun with its exact title:

```powershell
.\Add-PulseLandingQuickLinks.ps1 -Mode DryRun -WebPartTitle 'Exact title from ReferenceComponents.csv'
```

The script uses a **component ID**, resolved from the reference page and manifest. The Homepage Quick Links **catalogue app ID** in PulseHubApps is a different ID and must not be substituted.

If the reference has custom properties, additions are blocked until a shared configuration is reviewed. Inspect the JSON in Component.json; prepare a JSON object containing the intended web-part properties and pass it using `-WebPartPropertiesPath '.\ReviewedButtonProperties.json'` on both DryRun and Apply. Check any URLs, list IDs, page titles or other values that could belong specifically to Technology. Existing buttons retain their own settings when moved. The script never silently copies Technology-specific settings to other sites.

## 3. After review, apply to one selected site

Choose one approved **WouldAdd** or **WouldMoveToTop** row from Results.csv. Replace the value below with that row's **SiteUrl**, then run the preview again:

```powershell
$pilotSite = 'PASTE THE REVIEWED SITEURL HERE'
.\Add-PulseLandingQuickLinks.ps1 -Mode DryRun -SiteUrl $pilotSite
```

Once its preview is correct, run the same selection in Apply mode:

```powershell
.\Add-PulseLandingQuickLinks.ps1 -Mode Apply -SiteUrl $pilotSite
```

Use the same `-WebPartTitle` or `-WebPartPropertiesPath` options if they were needed for the reviewed dry run. Apply creates a page backup before Save, verifies saved content before explicitly republishing, and verifies the final result. PnP's save can preserve the version label; verification checks the persisted button/content and publication state directly. Look for **AppliedAndRepublished** or **AppliedAsDraft**, and **Verified = True**.

Open that homepage and check the button is first in the vertical section, existing content remains correct, and the button adds **that homepage** to your quick links. For an unpublished page, check it through your authorized draft view. Then preview it again: it should report **AlreadyPresent**.

## 4. After the pilot succeeds, apply the reviewed scope

Run a fresh full-hub dry run and review any changes in membership or publishing state before applying:

```powershell
.\Add-PulseLandingQuickLinks.ps1 -Mode DryRun
# Run only after reviewing that preview and the successful pilot:
.\Add-PulseLandingQuickLinks.ps1 -Mode Apply
```

Apply discovers current hub membership again. To keep an exact reviewed set, use a CSV with one **SiteUrl** column:

```powershell
.\Add-PulseLandingQuickLinks.ps1 -Mode DryRun -SiteListPath '.\ReviewedSites.csv'
.\Add-PulseLandingQuickLinks.ps1 -Mode Apply -SiteListPath '.\ReviewedSites.csv'
```

Preserve exclusions, `-IncludeHubSite` and any configuration options between preview and Apply. All run reports and backups should be kept for the rollout.

## Blocked or uncertain results

- **Blocked**: see Message. Examples: missing vertical section, multiple existing buttons, missing component, component version mismatch, checked-out/locked page, approval/scheduling requirements, insufficient edit access or concurrent changes. Resolve the specific cause and preview again. The script does not redesign pages or install apps. Use PulseHubApps separately if deployment is missing.
- **NeedsReviewAfterWrite**: Save or Publish was attempted and may have succeeded. Check the live homepage, Version History, Journal.jsonl and the reported **Before-*.json** backup before retrying. Writes are never automatically retried. A rerun may report AlreadyPresent even if a previous publication failed, because the button was saved; resolve publication explicitly after checking the page.
- **FatalError**: discovery/reference validation failed. Summary.json and Journal.jsonl explain the cause; ReferenceComponents.csv is available if component title resolution was reached.

If the error says **Homepage reads differ in ...**, inspect the referenced HomepageRead file. The script compares two reads with identical, explicit field selections and keeps immutable snapshots; it does not compare the initial file-lookup projection against a different list-item projection. Missing fields are reported separately. Dates, GUIDs, content-type values and checkout users are normalized for comparison; page body/header content remains exact. Genuine content, metadata or version differences still stop the operation. The older **Homepage changed during inspection** message did not identify the differing fields, so it could not establish whether an editor was responsible.

If the error says **Loaded page model does not match ...**, inspect the referenced PageIdentity file. Explicit reads request both the numeric `ID` field and the client `Id` property. Validation compares the model's linked item, library and full page path to the configured homepage; an optional PageId convenience cache is checked for consistency when populated. This safeguard is not bypassed for a different linked item, library or path.

Keep editors out of the selected homepages during Apply. Fresh reads detect changes before Save and Publish; they cannot eliminate the brief race between the final read and the write. Verification failures require reviewing the page instead of assuming the operation rolled back. Backups contain the original canvas/header, selected metadata, file state and control inventory; they are review/recovery records, not an automatic restore procedure. SharePoint Version History remains the first recovery option.

Sign-in persistence is optional with `-PersistLogin`. For a device code, use `-Authentication DeviceLogin` and omit `-ForceAuthentication` (PnP supports that option only for Interactive login).

## Offline validation

```powershell
.\Test-PulseLandingQuickLinks.ps1
```

The harness replaces every connection/server operation, exercises the installed PnP SDK locally, and writes a new TestResults folder. It does not sign in or connect to SharePoint. See VALIDATION.md for the development results and ANALYSIS-AND-PLAN.md for the implementation decisions.
