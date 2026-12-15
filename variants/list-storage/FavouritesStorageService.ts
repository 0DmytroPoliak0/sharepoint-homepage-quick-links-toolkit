import { SPHttpClient, SPHttpClientResponse } from '@microsoft/sp-http';
import type { WebPartContext } from '@microsoft/sp-webpart-base';
import type { IFavouriteItem } from '../models/IFavouriteItem';
import { FAVOURITES_FILE_VERSION, MY_FAVOURITES_LIST_SERVER_RELATIVE_URL } from './constants';
import { parseFavouritesFile, serializeFavouritesFile } from './favouritesFileModel';
import { normalizeSiteUrl, readResponseError, spErrorMessage } from './sharePointUtils';
import { toUserFileKey, toUserFavouritesFileName } from './userFileKey';

export interface IFavouritesLoadResult {
  items: IFavouriteItem[];
  fileExists: boolean;
}

interface IListMetadata {
  Id: string;
  BaseTemplate: number;
  EnableAttachments: boolean;
  ListItemEntityTypeFullName: string;
  RootFolder: { ServerRelativeUrl: string };
}

interface IStorageInfo {
  listUrl: string;
  itemType: string;
  userId: number;
}

interface IPersonalItem {
  Id: number;
  AuthorId: number;
  Title: string;
}

interface IAttachment {
  FileName: string;
}

interface IStorageLocks {
  request<T>(name: string, callback: () => Promise<T>): Promise<T>;
}

export class FavouritesStorageService {
  private static readonly _operations: Map<string, Promise<void>> = new Map();
  private _storageInfo: Promise<IStorageInfo> | undefined;

  public constructor(
    private readonly _context: WebPartContext,
    private readonly _storageSiteUrl: string,
    private readonly _entraUserId: string
  ) {}

  public get fileName(): string {
    return toUserFavouritesFileName(this._entraUserId);
  }

  public get storageSiteUrl(): string {
    return normalizeSiteUrl(this._storageSiteUrl);
  }

  public loadFavourites(): Promise<IFavouritesLoadResult> {
    return this._runExclusive(async () => {
      const info: IStorageInfo = await this._getStorageInfo();
      const item: IPersonalItem | undefined = await this._findOwnItem(info);
      if (!item) {
        return { items: [], fileExists: false };
      }

      const attachment: IAttachment | undefined = await this._findAttachment(info, item.Id);
      if (!attachment) {
        // A first upload may have failed after the empty list item was created.
        return { items: [], fileExists: false };
      }

      const response: SPHttpClientResponse = await this._get(
        this._attachmentValueUrl(info, item.Id, attachment.FileName),
        'Read personal quick links'
      );
      const text: string = await response.text();
      this._validateDocument(text);

      // An existing empty document must not trigger starter links again.
      return { items: parseFavouritesFile(text), fileExists: true };
    });
  }

  public saveFavourites(items: IFavouriteItem[]): Promise<void> {
    const body: string = serializeFavouritesFile(items);
    return this._runExclusive(async () => {
      const info: IStorageInfo = await this._getStorageInfo();
      let item: IPersonalItem | undefined = await this._findOwnItem(info);

      if (!item) {
        // SharePoint sets Created By to the signed-in user; do not set AuthorId.
        await this._post(
          `${info.listUrl}/items`,
          JSON.stringify({
            __metadata: { type: info.itemType },
            Title: toUserFileKey(this._entraUserId)
          }),
          'Create personal quick links item',
          { 'Content-Type': 'application/json;odata=verbose' }
        );

        // Resolve again so an ambiguous or incorrectly owned item is never used.
        item = await this._findOwnItem(info);
        if (!item) {
          throw new Error('The personal quick links item was created but could not be found. Try again.');
        }
      }

      const attachment: IAttachment | undefined = await this._findAttachment(info, item.Id);
      if (attachment) {
        // Update in place: users do not need permission to delete an attachment.
        await this._post(
          this._attachmentValueUrl(info, item.Id, attachment.FileName),
          body,
          'Update personal quick links attachment',
          { 'Content-Type': 'application/octet-stream', 'X-HTTP-Method': 'PUT' }
        );
      } else {
        await this._post(
          `${info.listUrl}/items(${item.Id})/AttachmentFiles/add(FileName='${this.fileName}')`,
          body,
          'Add personal quick links attachment',
          { 'Content-Type': 'application/octet-stream' }
        );
      }
    });
  }

  private async _getStorageInfo(): Promise<IStorageInfo> {
    if (!this._storageInfo) {
      this._storageInfo = this._resolveStorageInfo();
    }
    try {
      return await this._storageInfo;
    } catch (err: unknown) {
      // Allow a later retry after a temporary connection or configuration error.
      this._storageInfo = undefined;
      throw err;
    }
  }

  private async _resolveStorageInfo(): Promise<IStorageInfo> {
    const listPath: string = MY_FAVOURITES_LIST_SERVER_RELATIVE_URL;
    const encodedPath: string = encodeURIComponent(`'${listPath.replace(/'/g, "''")}'`);
    const metadataUrl: string = `${this.storageSiteUrl}/_api/web/GetList(@listUrl)` +
      `?@listUrl=${encodedPath}` +
      '&$select=Id,BaseTemplate,EnableAttachments,ListItemEntityTypeFullName,RootFolder/ServerRelativeUrl' +
      '&$expand=RootFolder';

    // SharePoint numeric user IDs belong to the storage site's site collection.
    const [list, user] = await Promise.all([
      this._getJson<IListMetadata>(metadataUrl, 'Resolve personal quick links list'),
      this._getJson<{ Id: number }>(
        `${this.storageSiteUrl}/_api/web/currentuser?$select=Id`,
        'Resolve current user on the storage site'
      )
    ]);

    const actualPath: string = (list.RootFolder?.ServerRelativeUrl ?? '').replace(/\/+$/, '');
    if (list.BaseTemplate !== 100 || actualPath.toLowerCase() !== listPath.toLowerCase()) {
      throw new Error('The configured personal quick links resource is not the expected SharePoint list.');
    }
    if (!list.EnableAttachments) {
      throw new Error('Attachments must be enabled on the personal quick links list.');
    }
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(list.Id) ||
        !list.ListItemEntityTypeFullName || !Number.isInteger(user.Id) || user.Id <= 0) {
      throw new Error('SharePoint returned incomplete personal quick links storage information.');
    }

    return {
      listUrl: `${this.storageSiteUrl}/_api/web/lists(guid'${list.Id}')`,
      itemType: list.ListItemEntityTypeFullName,
      userId: user.Id
    };
  }

  private async _findOwnItem(info: IStorageInfo): Promise<IPersonalItem | undefined> {
    // The GUID identifies the record; SharePoint permissions enforce ownership.
    const key: string = toUserFileKey(this._entraUserId);
    const filter: string = encodeURIComponent(`Title eq '${key}' and AuthorId eq ${info.userId}`);
    const rows: IPersonalItem[] = await this._getCollection<IPersonalItem>(
      `${info.listUrl}/items?$select=Id,AuthorId,Title&$filter=${filter}&$top=2`,
      'Find personal quick links item'
    );
    if (rows.length > 1) {
      throw new Error('More than one personal quick links item was found for your account. Contact the site owner.');
    }

    const item: IPersonalItem | undefined = rows[0];
    if (item && (!Number.isInteger(item.Id) || item.Id <= 0 ||
        item.AuthorId !== info.userId || item.Title.toLowerCase() !== key)) {
      throw new Error('The personal quick links item does not match the signed-in user.');
    }
    return item;
  }

  private async _findAttachment(info: IStorageInfo, itemId: number): Promise<IAttachment | undefined> {
    const files: IAttachment[] = await this._getCollection<IAttachment>(
      `${info.listUrl}/items(${itemId})/AttachmentFiles?$select=FileName`,
      'Find personal quick links attachment'
    );
    const expected: string = this.fileName.toLowerCase();
    const attachment: IAttachment | undefined = files.find(
      (file) => file.FileName.toLowerCase() === expected
    );
    if (!attachment && files.length > 0) {
      // Do not overwrite an unexpected attachment by treating it as a new user.
      throw new Error('Your personal quick links item has an unexpected attachment. Contact the site owner.');
    }
    return attachment;
  }

  private _attachmentValueUrl(info: IStorageInfo, itemId: number, fileName: string): string {
    const encodedName: string = encodeURIComponent(fileName.replace(/'/g, "''"));
    return `${info.listUrl}/items(${itemId})/AttachmentFiles('${encodedName}')/$value`;
  }

  private _validateDocument(text: string): void {
    let document: unknown;
    try {
      document = JSON.parse(text);
    } catch {
      throw new Error('Your saved quick links attachment contains invalid JSON. Contact the site owner.');
    }
    if (Array.isArray(document)) {
      return;
    }
    if (document && typeof document === 'object') {
      const record = document as Record<string, unknown>;
      if (record.version === FAVOURITES_FILE_VERSION && Array.isArray(record.favourites)) {
        return;
      }
    }
    throw new Error('Your saved quick links attachment has an unsupported format. Contact the site owner.');
  }

  private async _getCollection<T>(url: string, action: string): Promise<T[]> {
    const data = await this._getJson<{ value: T[] }>(url, action);
    if (!Array.isArray(data.value)) {
      throw new Error(`${action}: SharePoint returned an unexpected collection response.`);
    }
    return data.value;
  }

  private async _getJson<T>(url: string, action: string): Promise<T> {
    const response: SPHttpClientResponse = await this._get(url, action);
    try {
      return await response.json() as T;
    } catch (err: unknown) {
      throw new Error(`${action}: SharePoint returned invalid JSON (${spErrorMessage(err)}).`);
    }
  }

  private async _get(url: string, action: string): Promise<SPHttpClientResponse> {
    let response: SPHttpClientResponse;
    try {
      response = await this._context.spHttpClient.get(url, SPHttpClient.configurations.v1, {
        headers: {
          Accept: 'application/json;odata=nometadata',
          'odata-version': '',
          'Cache-Control': 'no-cache'
        }
      });
    } catch (err: unknown) {
      throw new Error(`${action}: ${spErrorMessage(err)}`);
    }
    if (!response.ok) {
      throw new Error(`${action} (${response.status}): ${await readResponseError(response)}`);
    }
    return response;
  }

  private async _post(
    url: string,
    body: string,
    action: string,
    headers: Record<string, string>
  ): Promise<void> {
    let response: SPHttpClientResponse;
    try {
      response = await this._context.spHttpClient.post(url, SPHttpClient.configurations.v1, {
        headers: { Accept: 'application/json;odata=nometadata', 'odata-version': '', ...headers },
        body
      });
    } catch (err: unknown) {
      throw new Error(`${action}: ${spErrorMessage(err)}`);
    }
    if (!response.ok) {
      throw new Error(`${action} (${response.status}): ${await readResponseError(response)}`);
    }
  }

  private _runExclusive<T>(operation: () => Promise<T>): Promise<T> {
    const key: string = `pulse-quick-links:${this.storageSiteUrl}:${toUserFileKey(this._entraUserId)}`;
    const previous: Promise<void> = FavouritesStorageService._operations.get(key) ?? Promise.resolve();
    const result: Promise<T> = previous.then(async () => {
      const locks: IStorageLocks | undefined = typeof navigator === 'undefined'
        ? undefined
        : (navigator as unknown as { locks?: IStorageLocks }).locks;
      // Coordinate both web parts and, where supported, tabs in the same browser.
      return locks ? locks.request(key, operation) : operation();
    });
    const settled: Promise<void> = result.then(() => undefined, () => undefined);
    FavouritesStorageService._operations.set(key, settled);
    settled.then(() => {
      if (FavouritesStorageService._operations.get(key) === settled) {
        FavouritesStorageService._operations.delete(key);
      }
    }).catch(() => undefined);
    return result;
  }
}
