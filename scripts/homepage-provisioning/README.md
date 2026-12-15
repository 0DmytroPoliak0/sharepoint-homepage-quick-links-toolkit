# Pulse landing quick links

Extract these four files into the existing PulseLandingQuickLinks-Server folder on N:, replacing matching files. Keep the existing PilotDiagnostics-20261105-220600Z-07f9c8c3 subfolder and reports.

Use PowerShell 7.4+ with PnP.PowerShell 3.2.0 or later. Run commands from that N-drive folder.

## Complete the saved pilot

The button is already saved on PulseTestSiteCreation09-FH. All 11 original controls, including Banner, were preserved. The previous error came from an empty legacy header placeholder becoming blank; the verifier now recognizes that specific case.

Preview first (SharePoint reads only):

```powershell
.\Resume-PulsePilotPublication.ps1 -Mode DryRun -ForceAuthentication
```

Only if the result is **ReadyToPublish**, publish the existing saved pilot:

```powershell
.\Resume-PulsePilotPublication.ps1 -Mode Publish
```

Expect **PublishedAndVerified**. This publishes the one pilot page without another Save or button addition. If either command reports a different result, share its summary before retrying. Keep the publication receipt in the printed report location; it prevents repeated publication attempts.

Check the pilot in a browser: Banner and other content remain correct, the button is first in the vertical section, and clicking it adds the page to your personal homepage quick links. Then verify rerunning would make no change:

```powershell
.\Add-PulseLandingQuickLinks.ps1 -Mode DryRun -SiteUrl 'https://example.sharepoint.com/sites/sample-e4263878'
```

Expect **AlreadyPresent**. Share the summaries and browser-check result before the wider rollout. The reviewed hub preview still has 98 pages with pending draft edits and 14 pages without vertical sections to resolve.

## Included files

- Add-PulseLandingQuickLinks.ps1: ordinary DryRun/Apply entry point.
- PulseLandingQuickLinks.psm1: shared implementation required by both scripts.
- Resume-PulsePilotPublication.ps1: guarded completion of this saved pilot.
- README.md: these instructions.
