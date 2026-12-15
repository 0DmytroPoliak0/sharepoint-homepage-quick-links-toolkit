import * as React from 'react';
import { Icon, MessageBar, MessageBarType, Spinner, SpinnerSize, Stack } from '@fluentui/react';
import styles from './MyFavourites.module.scss';
import type { IMyFavouritesProps } from './IMyFavouritesProps';
import type { ICatalogItem } from '../models/ICatalogItem';
import type { IFavouriteItem } from '../models/IFavouriteItem';
import {
  resolveFavouritesForView,
  stripFavouritesForStorage
} from '../services/favouritesCatalogMerge';
import FavouritesGrid from './FavouritesGrid';
import ManageFavouritesPanel from './ManageFavouritesPanel';

const MyFavourites: React.FC<IMyFavouritesProps> = (props) => {
  const { storageService, catalogService, maxRows } = props;

  const [storedItems, setStoredItems] = React.useState<IFavouriteItem[]>([]);
  const [catalog, setCatalog] = React.useState<ICatalogItem[]>([]);
  const [loading, setLoading] = React.useState<boolean>(true);
  const [busy, setBusy] = React.useState<boolean>(false);
  const [error, setError] = React.useState<string | undefined>(undefined);
  const [manageOpen, setManageOpen] = React.useState<boolean>(false);

  const viewItems: IFavouriteItem[] = React.useMemo(
    () => resolveFavouritesForView(storedItems, catalog),
    [storedItems, catalog]
  );

  const loadFavourites = React.useCallback(async () => {
    setLoading(true);
    setError(undefined);
    try {
      const [loaded, catalogRows] = await Promise.all([
        storageService.loadFavourites(),
        catalogService.loadCatalogAll()
      ]);
      setStoredItems(loaded);
      setCatalog(catalogRows);
    } catch (err: unknown) {
      const msg: string = err instanceof Error ? err.message : String(err);
      setError(msg);
      setStoredItems([]);
      setCatalog([]);
    } finally {
      setLoading(false);
    }
  }, [storageService, catalogService]);

  React.useEffect(() => {
    loadFavourites().catch(() => undefined);
  }, [loadFavourites]);

  const handleSave = React.useCallback(
    async (nextItems: IFavouriteItem[]) => {
      setBusy(true);
      setError(undefined);
      try {
        const toStore: IFavouriteItem[] = stripFavouritesForStorage(nextItems);
        await storageService.saveFavourites(toStore);
        const catalogRows: ICatalogItem[] = await catalogService.loadCatalogAll();
        setCatalog(catalogRows);
        setStoredItems(toStore);
        setManageOpen(false);
      } catch (err: unknown) {
        const msg: string = err instanceof Error ? err.message : String(err);
        throw new Error(msg);
      } finally {
        setBusy(false);
      }
    },
    [storageService, catalogService]
  );

  return (
    <section className={styles.myFavourites}>
      <header className={styles.header}>
        <h2 className={styles.headerTitle}>My Favourites</h2>
        <button
          type="button"
          className={styles.manageButton}
          onClick={() => setManageOpen(true)}
          disabled={loading || busy}
          aria-label="Manage my favourites"
        >
          <span className={styles.manageIconWrap} aria-hidden="true">
            <Icon iconName="Contact" className={styles.manageIconPerson} />
            <Icon iconName="Settings" className={styles.manageIconGear} />
          </span>
        </button>
      </header>

      {error ? <MessageBar messageBarType={MessageBarType.error}>{error}</MessageBar> : null}

      {loading ? (
        <Spinner size={SpinnerSize.medium} label="Loading your favourites..." />
      ) : (
        <Stack tokens={{ childrenGap: 12 }}>
          <FavouritesGrid items={viewItems} mode="view" maxRows={maxRows} />
        </Stack>
      )}

      <ManageFavouritesPanel
        isOpen={manageOpen}
        items={storedItems}
        catalog={catalog}
        catalogService={catalogService}
        busy={busy}
        maxRows={maxRows}
        onDismiss={() => setManageOpen(false)}
        onSave={handleSave}
      />
    </section>
  );
};

export default MyFavourites;
