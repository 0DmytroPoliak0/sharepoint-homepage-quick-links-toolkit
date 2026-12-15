import * as React from 'react';
import * as ReactDom from 'react-dom';
import { Version } from '@microsoft/sp-core-library';
import {
  type IPropertyPaneConfiguration,
  PropertyPaneTextField,
  PropertyPaneToggle
} from '@microsoft/sp-property-pane';
import { BaseClientSideWebPart } from '@microsoft/sp-webpart-base';
import { IReadonlyTheme } from '@microsoft/sp-component-base';

import * as strings from 'AddFavouriteWebPartStrings';
import AddFavourite from './components/AddFavourite';
import type { IAddFavouriteLinkConfig, IAddFavouriteProps } from './components/IAddFavouriteProps';
import { FavouritesStorageService } from '../myFavourites/services/FavouritesStorageService';
import { resolveStorageSiteUrl } from '../myFavourites/services/sharePointUtils';
import { propertyPaneWithoutVisibilityGroup } from '../shared/propertyPaneTypes';

export interface IAddFavouriteWebPartProps {
  storageSiteUrl: string;
  linkTitle: string;
  linkUrl: string;
  description: string;
  internal: boolean;
  helpInfo: string;
}

export default class AddFavouriteWebPart extends BaseClientSideWebPart<IAddFavouriteWebPartProps> {
  private _storageService!: FavouritesStorageService;

  public render(): void {
    const link: IAddFavouriteLinkConfig = {
      title: this.properties.linkTitle ?? '',
      url: this.properties.linkUrl ?? '',
      description: this.properties.description ?? '',
      internal: this.properties.internal === true,
      helpInfo: this.properties.helpInfo ?? ''
    };

    const element: React.ReactElement<IAddFavouriteProps> = React.createElement(AddFavourite, {
      storageService: this._storageService,
      link
    });

    ReactDom.render(element, this.domElement);
  }

  protected onInit(): Promise<void> {
    this._initServices();
    return Promise.resolve();
  }

  protected onPropertyPaneFieldChanged(propertyPath: string, oldValue: unknown, newValue: unknown): void {
    if (oldValue !== newValue) {
      if (propertyPath === 'storageSiteUrl') {
        this._initServices();
      }
      this.render();
    }
    super.onPropertyPaneFieldChanged(propertyPath, oldValue, newValue);
  }

  private _initServices(): void {
    const siteUrl: string = resolveStorageSiteUrl(
      this.properties.storageSiteUrl,
      this.context.pageContext.web.absoluteUrl
    );
    this._storageService = new FavouritesStorageService(
      this.context,
      siteUrl,
      this.context.pageContext.user.loginName
    );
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
              groupName: strings.LinkGroupName,
              groupFields: [
                PropertyPaneTextField('linkTitle', {
                  label: strings.LinkTitleLabel
                }),
                PropertyPaneTextField('linkUrl', {
                  label: strings.LinkUrlLabel,
                  placeholder: 'https://'
                }),
                PropertyPaneTextField('description', {
                  label: strings.DescriptionLabel,
                  multiline: true,
                  rows: 3
                }),
                PropertyPaneToggle('internal', {
                  label: strings.InternalLabel,
                  checked: this.properties.internal === true
                }),
                PropertyPaneTextField('helpInfo', {
                  label: strings.HelpInfoLabel,
                  description: strings.HelpInfoDescription,
                  multiline: true,
                  rows: 3
                })
              ]
            },
            {
              groupName: strings.StorageGroupName,
              groupFields: [
                PropertyPaneTextField('storageSiteUrl', {
                  label: strings.StorageSiteUrlLabel,
                  description: strings.StorageSiteUrlDescription,
                  placeholder: 'https://contoso.sharepoint.com/sites/favourites'
                })
              ]
            }
          ]
        }
      ]
    });
  }
}
