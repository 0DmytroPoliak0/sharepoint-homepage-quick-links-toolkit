import type { FavouritesStorageService } from '../../myFavourites/services/FavouritesStorageService';

export interface IAddFavouriteLinkConfig {
  title: string;
  url: string;
  description: string;
  internal: boolean;
  helpInfo: string;
}

export interface IAddFavouriteProps {
  storageService: FavouritesStorageService;
  link: IAddFavouriteLinkConfig;
}
