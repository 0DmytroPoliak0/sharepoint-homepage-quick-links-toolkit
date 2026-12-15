declare interface IAddFavouriteWebPartStrings {
  PropertyPaneDescription: string;
  StorageGroupName: string;
  StorageSiteUrlLabel: string;
  StorageSiteUrlDescription: string;
  LinkGroupName: string;
  LinkTitleLabel: string;
  LinkUrlLabel: string;
  DescriptionLabel: string;
  InternalLabel: string;
  HelpInfoLabel: string;
  HelpInfoDescription: string;
}

declare module 'AddFavouriteWebPartStrings' {
  const strings: IAddFavouriteWebPartStrings;
  export = strings;
}
