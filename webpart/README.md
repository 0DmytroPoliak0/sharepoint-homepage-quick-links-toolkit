# Pulse Homepage Quick Links

**Homepage Quick Links (HPQL)** lets Fraser Health staff save and reorder personal shortcuts on Pulse. The SPFx solution contains two web parts.

| Web part | What it does |
| --- | --- |
| **Pulse homepage quick links** | Displays saved shortcuts. **Manage my homepage quick links** lets staff add from the catalogue, add or edit a manual link, remove links, and reorder them by mouse or touch. Changes apply when staff select **Save**. |
| **Pulse add homepage quick link** | Adds the current page or a link configured by the page owner to the signed-in user’s shortcuts. |

## Build and deploy

Use **Node.js 22** (`22.14.0` or later in the 22.x series). The project uses SPFx 1.22.2, React 17, and Fluent UI.

```sh
npm ci
npm run build
```

The build runs the tests and creates `sharepoint/solution/myfavourites.sppkg`. The App Catalog reads the release version from [`config/package-solution.json`](config/package-solution.json). The current package version is **1.0.10.0**.

1. Test the package in FHA Test. For an upgrade, upload it to the SharePoint App Catalog and select **Replace**.
2. For App Availability, select **Only enable this app**. Apply the update in **Site contents** if the existing site installation offers one.
3. On an existing Pulse page, use a staff account to check that saved links and the catalogue load. Add or reorder a link, save, then refresh. Check scrolling in Manage in a narrow desktop window and on a phone.
4. Use the same tested package for the HealthBC production App Catalog.

## SharePoint configuration

The web parts select the Pulse site from the current tenant. Both FHA Test and HealthBC production use `/sites/pulse-FH`.

- **Pulse homepage quick links** stores each user’s saved links in a JSON attachment on their list item. The list uses item-level permissions for staff to read and edit their own items.
- **Pulse homepage quick links catalogue** supplies shared links and starter links. Staff need read access to the catalogue.
- The optional **How to use homepage quick links** URL is set on the homepage web part instance.

## Where to make changes

- [`src/webparts/myFavourites`](src/webparts/myFavourites) contains the homepage, Manage panel, and SharePoint storage and catalogue services.
- [`src/webparts/addFavourite`](src/webparts/addFavourite) contains the web part that adds the current page or a configured link.
- [`src/webparts/shared`](src/webparts/shared) contains the shared theme styles and variables.

[License](LICENSE)
