import * as React from 'react';
import * as ReactDom from 'react-dom';
import { Version } from '@microsoft/sp-core-library';
import {
  type IPropertyPaneConfiguration,
  PropertyPaneSlider,
  PropertyPaneTextField
} from '@microsoft/sp-property-pane';
import { BaseClientSideWebPart } from '@microsoft/sp-webpart-base';
import { IReadonlyTheme } from '@microsoft/sp-component-base';

import * as strings from 'MyFavouritesWebPartStrings';
import MyFavourites from './components/MyFavourites';
import { IMyFavouritesProps } from './components/IMyFavouritesProps';
import { CatalogService } from './services/CatalogService';
import { FavouritesStorageService } from './services/FavouritesStorageService';
import { DEFAULT_MAX_ROWS, normalizeMaxRows } from './services/gridLayout';
import { resolveStorageSiteUrl } from './services/sharePointUtils';
import { propertyPaneWithoutVisibilityGroup } from '../shared/propertyPaneTypes';

export interface IMyFavouritesWebPartProps {
  storageSiteUrl: string;
  maxRows: number;
}

export default class MyFavouritesWebPart extends BaseClientSideWebPart<IMyFavouritesWebPartProps> {
  private _storageService!: FavouritesStorageService;
  private _catalogService!: CatalogService;

  public render(): void {
    const element: React.ReactElement<IMyFavouritesProps> = React.createElement(MyFavourites, {
      storageService: this._storageService,
      catalogService: this._catalogService,
      maxRows: normalizeMaxRows(this.properties.maxRows)
    });

    ReactDom.render(element, this.domElement);
  }

  protected onInit(): Promise<void> {
    this._initServices();
    return Promise.resolve();
  }

  protected onPropertyPaneFieldChanged(propertyPath: string, oldValue: unknown, newValue: unknown): void {
    if (
      (propertyPath === 'storageSiteUrl' || propertyPath === 'maxRows') &&
      oldValue !== newValue
    ) {
      if (propertyPath === 'storageSiteUrl') {
        this._initServices();
      }
      this.render();
    }
    super.onPropertyPaneFieldChanged(propertyPath, oldValue, newValue);
  }

  private _resolvedStorageSiteUrl(): string {
    return resolveStorageSiteUrl(
      this.properties.storageSiteUrl,
      this.context.pageContext.web.absoluteUrl
    );
  }

  private _initServices(): void {
    const siteUrl: string = this._resolvedStorageSiteUrl();
    this._storageService = new FavouritesStorageService(
      this.context,
      siteUrl,
      this.context.pageContext.user.loginName
    );
    this._catalogService = new CatalogService(this.context, siteUrl);
  }

  protected onThemeChanged(currentTheme: IReadonlyTheme | undefined): void {
    if (!currentTheme) {
      return;
    }

    const { semanticColors } = currentTheme;
    if (semanticColors) {
      this.domElement.style.setProperty('--bodyText', semanticColors.bodyText || null);
      this.domElement.style.setProperty('--link', semanticColors.link || null);
      this.domElement.style.setProperty('--linkHovered', semanticColors.linkHovered || null);
    }
  }

  protected onDispose(): void {
    ReactDom.unmountComponentAtNode(this.domElement);
  }

  protected get dataVersion(): Version {
    return Version.parse('1.0');
  }

  protected getPropertyPaneConfiguration(): IPropertyPaneConfiguration {
    return propertyPaneWithoutVisibilityGroup({
      pages: [
        {
          header: {
            description: strings.PropertyPaneDescription
          },
          groups: [
            {
              groupName: strings.StorageGroupName,
              groupFields: [
                PropertyPaneTextField('storageSiteUrl', {
                  label: strings.StorageSiteUrlLabel,
                  description: strings.StorageSiteUrlDescription,
                  placeholder: 'https://contoso.sharepoint.com/sites/favourites'
                })
              ]
            },
            {
              groupName: strings.DisplayGroupName,
              groupFields: [
                PropertyPaneSlider('maxRows', {
                  label: strings.MaxRowsLabel,
                  min: 1,
                  max: 10,
                  step: 1,
                  showValue: true,
                  value: normalizeMaxRows(this.properties.maxRows ?? DEFAULT_MAX_ROWS)
                })
              ]
            }
          ]
        }
      ]
    });
  }
}
