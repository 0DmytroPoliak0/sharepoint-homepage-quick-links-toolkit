# Replace the personal quick links storage service

These files are a separate draft. No application source files or SharePoint settings were changed.

## 1. Copy the service

Copy all contents of this folder's `FavouritesStorageService.ts` into:

`workspace`

Replace the whole existing file and save it. The draft's relative imports are intended for that destination, not for execution in this draft folder.

The service resolves Jen's list by its URL, verifies that it is a custom list with attachments enabled, and resolves the current SharePoint user on the storage site. It looks up an item by Entra GUID in Title and matching Created By. First save creates an item as the signed-in user and attaches the existing JSON format. Later saves use PUT on the attachment. It performs no delete requests or permission changes.

An existing saved empty favourites array remains an existing document. Permission errors, invalid JSON, unexpected attachment names and duplicate owned rows fail explicitly. An item with no attachment can be retried after a failed first upload.

## 2. Remove the obsolete fourth constructor argument

In BOTH of these files:

`workspace`

`workspace`

Find:

```ts
    this._storageService = new FavouritesStorageService(
      this.context,
      storageSiteUrl,
      resolveEntraUserId(this.context),
      this.context.pageContext.user.loginName
    );
```

Replace with:

```ts
    this._storageService = new FavouritesStorageService(
      this.context,
      storageSiteUrl,
      resolveEntraUserId(this.context)
    );
```

Leave the rest of each `_initServices()` method as it is. The legacy helpers can remain in `userFileKey.ts`; they are no longer used by this service.

## 3. Remove the obsolete library constant

In:

`workspace`

Delete just this block:

```ts
// Keep this until the next step replaces the library storage service.
export const MY_FAVOURITES_LIBRARY_TITLE: string =
  'Pulse homepage quick links';
```

Keep the list path, tenant resolver, catalogue constant and file version.

## 4. Check the edits

Save all files, then run in the project terminal:

```powershell
npx tsc --noEmit --incremental false
```

After that passes, run:

```powershell
npm run build
```

Building does not deploy the package. Inspect any failures before deploying to the test tenant.

## 5. Test tenant verification after deployment

- New user: defaults initialize and a new owned list item receives the GUID-named JSON attachment.
- Refresh: favourites reload from the attachment.
- Manage: Add, Update, Remove, reorder, Save and Cancel retain their current behaviour.
- Remove all links and Save: refresh stays empty and does not restore defaults.
- Page Add: saves through the same list storage service.
- Ordinary account with Jen's custom no-delete permission: first save, later save and Remove succeed.
- Two ordinary accounts: neither can read or modify the other's item or attachment, including direct REST/attachment access.
- Verify Title is indexed before release at scale; this code does not change list settings or create indexes.

The code coordinates operations across service instances in the same page and uses Web Locks for tabs in the same browser where available. This is not a server-wide uniqueness constraint: simultaneous first saves from different devices can still race. Existing duplicate owned rows cause a clear error rather than silently choosing a record.

No production migration or old-library fallback is included. Production still needs the equivalent list, permissions and acceptance checks.

## Draft verification

The draft and the two constructor edits were type-checked against the existing project using in-memory overlays, without changing source files. Twelve mocked storage checks passed. Live SharePoint REST and permission acceptance tests remain pending.

Primary reference for adding and updating attachments:

https://learn.microsoft.com/en-us/sharepoint/dev/sp-add-ins/working-with-folders-and-files-with-rest#working-with-files-attached-to-list-items-by-using-rest
