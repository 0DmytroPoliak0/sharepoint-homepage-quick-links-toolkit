declare interface IMyFavouritesWebPartStrings {
  PropertyPaneDescription: string;
  StorageGroupName: string;
  StorageSiteUrlLabel: string;
  StorageSiteUrlDescription: string;
  DisplayGroupName: string;
  MaxRowsLabel: string;
  MaxRowsDescription: string;
}

declare module 'MyFavouritesWebPartStrings' {
  const strings: IMyFavouritesWebPartStrings;
  export = strings;
}
