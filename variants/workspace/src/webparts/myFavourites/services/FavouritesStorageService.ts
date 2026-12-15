import { SPHttpClient, SPHttpClientResponse } from '@microsoft/sp-http';
import type { WebPartContext } from '@microsoft/sp-webpart-base';
import type { IFavouriteItem } from '../models/IFavouriteItem';
import { MY_FAVOURITES_LIBRARY_TITLE } from './constants';
import { parseFavouritesFile, serializeFavouritesFile } from './favouritesFileModel';
import { normalizeSiteUrl, readResponseError, spErrorMessage } from './sharePointUtils';
import { toUserFavouritesFileName } from './userFileKey';

interface IRootFolderResponse {
  ServerRelativeUrl?: string;
}

export class FavouritesStorageService {
  private _folderServerRelativeUrl: string | undefined;

  public constructor(
    private readonly _context: WebPartContext,
    private readonly _storageSiteUrl: string,
    private readonly _userLoginName: string
  ) {}

  public get fileName(): string {
    return toUserFavouritesFileName(this._userLoginName);
  }

  public get storageSiteUrl(): string {
    return normalizeSiteUrl(this._storageSiteUrl);
  }

  public async loadFavourites(): Promise<IFavouriteItem[]> {
    const url: string = `${this.storageSiteUrl}/_api/web/lists/getbytitle('${encodeURIComponent(
      MY_FAVOURITES_LIBRARY_TITLE
    )}')/RootFolder/Files('${encodeURIComponent(this.fileName)}')/$value`;

    let response: SPHttpClientResponse;
    try {
      response = await this._context.spHttpClient.get(url, SPHttpClient.configurations.v1, {
        headers: {
          Accept: 'application/json;odata=nometadata'
        }
      });
    } catch (err: unknown) {
      throw new Error(`Failed to read favourites file: ${spErrorMessage(err)}`);
    }

    if (response.status === 404) {
      return [];
    }

    if (!response.ok) {
      throw new Error(
        `Failed to read favourites file (${response.status}): ${await readResponseError(response)}`
      );
    }

    const text: string = await response.text();
    return parseFavouritesFile(text);
  }

  public async saveFavourites(items: IFavouriteItem[]): Promise<void> {
    const folderUrl: string = await this._getLibraryFolderServerRelativeUrl();
    const escapedFolder: string = folderUrl.replace(/'/g, "''");
    const escapedFile: string = this.fileName.replace(/'/g, "''");
    const uploadUrl: string = `${this.storageSiteUrl}/_api/web/GetFolderByServerRelativeUrl('${escapedFolder}')/Files/add(url='${escapedFile}',overwrite=true)`;

    const body: string = serializeFavouritesFile(items);
    let response: SPHttpClientResponse;
    try {
      response = await this._context.spHttpClient.post(uploadUrl, SPHttpClient.configurations.v1, {
        headers: {
          Accept: 'application/json;odata=nometadata',
          'Content-Type': 'application/json; charset=utf-8'
        },
        body
      });
    } catch (err: unknown) {
      throw new Error(`Failed to save favourites file: ${spErrorMessage(err)}`);
    }

    if (!response.ok) {
      throw new Error(
        `Failed to save favourites file (${response.status}): ${await readResponseError(response)}`
      );
    }
  }

  private async _getLibraryFolderServerRelativeUrl(): Promise<string> {
    if (this._folderServerRelativeUrl) {
      return this._folderServerRelativeUrl;
    }

    const url: string = `${this.storageSiteUrl}/_api/web/lists/getbytitle('${encodeURIComponent(
      MY_FAVOURITES_LIBRARY_TITLE
    )}')/RootFolder`;

    let response: SPHttpClientResponse;
    try {
      response = await this._context.spHttpClient.get(url, SPHttpClient.configurations.v1, {
        headers: {
          Accept: 'application/json;odata=nometadata'
        }
      });
    } catch (err: unknown) {
      throw new Error(`Failed to resolve MyFavourites library: ${spErrorMessage(err)}`);
    }

    if (!response.ok) {
      throw new Error(
        `MyFavourites library was not found (${response.status}): ${await readResponseError(response)}`
      );
    }

    const data = (await response.json()) as IRootFolderResponse;
    const serverRelativeUrl: string | undefined = data.ServerRelativeUrl;
    if (!serverRelativeUrl) {
      throw new Error('Could not resolve the server-relative URL for the MyFavourites library.');
    }

    this._folderServerRelativeUrl = serverRelativeUrl;
    return serverRelativeUrl;
  }
}
