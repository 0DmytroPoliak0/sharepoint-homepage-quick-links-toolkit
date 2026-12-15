# Whole-hub dry run from the server

The whole-hub preview has now been reviewed: 198 sites, 182 planned additions, 2 already correct, 14 without vertical sections, zero failures. Use **PILOT-APPLY.md** and **PulseLandingQuickLinks-Pilot-20261105.zip** for the next one-site pilot. The instructions below remain available for repeating a whole-hub preview. The pilot package includes the original four review reports and grouped CSVs; it excludes local test-run folders.

1. Copy the latest **PulseLandingQuickLinks-Server.zip** to the existing shared scripts location on **N:** and extract it into its **PulseLandingQuickLinks-Server** folder. Keep Add-PulseLandingQuickLinks.ps1 and PulseLandingQuickLinks.psm1 together. Replace those two files from the updated package if an earlier package is already there; preserve any existing Reports folders.
2. Open **PowerShell 7.4 or later** on the server. Use a SharePoint account with active tenant administration access for the interactive sign-in. A server administrator account must also have the required SharePoint access; Windows privileges alone do not provide it.
3. PnP.PowerShell **3.2.0 or later** is supported, matching PulseHubApps' minimum. The script has been checked separately with 3.2.0 and 3.4.1. To see available versions:

   ```powershell
   Get-Module -ListAvailable PnP.PowerShell | Select-Object Name, Version
   ```

4. Open PowerShell in the extracted N-drive folder and run **DryRun**:

   ```powershell
   .\Add-PulseLandingQuickLinks.ps1 -Mode DryRun -ForceAuthentication
   ```

This selects all directly associated Pulse hub sites. The hub's own homepage is excluded by default. If that homepage should also be assessed, add `-IncludeHubSite` to the same command.

The command discovers the current hub membership and checks each site's configured homepage. DryRun makes no SharePoint page changes, saves or publications. It creates local reports on the server under the signed-in Windows user's `%LOCALAPPDATA%\PulseLandingQuickLinks\Reports\<run-id>`. Read access to the shared script folder is enough for the script's local reports. Use `-ReportDirectory` if a different writable report location is preferable.

The first server attempt stopped at Import-Module because the original launcher required 3.4.1. It performed no SharePoint checks or changes. Use the updated package with minimum 3.2.0; **PulseLandingQuickLinks-Server-PnP32.zip** identifies this compatibility update. If no version 3.2.0 or later is available, report the version output before proceeding.

At completion, bring back **Summary.json**, **Sites.csv** and **Results.csv**, plus the terminal summary. If the run stops, also bring back **Journal.jsonl** and any referenced **PageIdentity-*.json** or **HomepageRead-*.json**. The chat cannot directly inspect files that exist only on the server. Reports may contain internal URLs and account names; use your normal authorized transfer method.

Review all selected sites, planned adds/moves, blocked rows and **ExistingDraftWillBePublished** flags. Keep this run in DryRun mode. Apply instructions follow after the full preview has been reviewed and an appropriate pilot selected.
