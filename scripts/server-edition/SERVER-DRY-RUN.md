# Whole-hub dry run from the server

The Technology reference preview passed. Use the current server package for the next full-hub preview. The package contains the latest command/module and guides; it excludes local test runs and SharePoint reports.

1. Copy **PulseLandingQuickLinks-Server.zip** to the server and extract it into a folder, for example `C:\Scripts\PulseLandingQuickLinks`.
2. Open **PowerShell 7.4 or later** on the server. Use a SharePoint account with active tenant administration access for the interactive sign-in. A server administrator account must also have the required SharePoint access; Windows privileges alone do not provide it.
3. If PnP.PowerShell 3.4.1 or later is not installed for that account, install the validated version:

   ```powershell
   Install-Module PnP.PowerShell -RequiredVersion 3.4.1 -Scope CurrentUser
   ```

4. Change to the extracted folder and run **DryRun**:

   ```powershell
   Set-Location 'C:\Scripts\PulseLandingQuickLinks'
   .\Add-PulseLandingQuickLinks.ps1 -Mode DryRun -ForceAuthentication
   ```

This selects all directly associated Pulse hub sites. The hub's own homepage is excluded by default. If that homepage should also be assessed, add `-IncludeHubSite` to the same command.

The command discovers the current hub membership and checks each site's configured homepage. DryRun makes no SharePoint page changes, saves or publications. It creates local reports on the server under the signed-in Windows user's `%LOCALAPPDATA%\PulseLandingQuickLinks\Reports\<run-id>`. Use `-ReportDirectory 'C:\Scripts\PulseLandingQuickLinks\Reports'` if a different writable report location is preferable.

At completion, bring back **Summary.json**, **Sites.csv** and **Results.csv**, plus the terminal summary. If the run stops, also bring back **Journal.jsonl** and any referenced **PageIdentity-*.json** or **HomepageRead-*.json**. The chat cannot directly inspect files that exist only on the server. Reports may contain internal URLs and account names; use your normal authorized transfer method.

Review all selected sites, planned adds/moves, blocked rows and **ExistingDraftWillBePublished** flags. Keep this run in DryRun mode. Apply instructions follow after the full preview has been reviewed and an appropriate pilot selected.
