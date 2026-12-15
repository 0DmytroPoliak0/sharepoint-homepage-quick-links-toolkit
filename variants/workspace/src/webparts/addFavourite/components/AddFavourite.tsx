import * as React from 'react';
import { Icon, IconButton, MessageBar, MessageBarType, Spinner, SpinnerSize, TooltipHost } from '@fluentui/react';
import type { IFavouriteItem } from '../../myFavourites/models/IFavouriteItem';
import { stripFavouritesForStorage } from '../../myFavourites/services/favouritesCatalogMerge';
import { normalizeFavouriteItem } from '../../myFavourites/services/favouritesFileModel';
import type { IAddFavouriteProps } from './IAddFavouriteProps';
import styles from './AddFavourite.module.scss';

const INTERNAL_TOOLTIP: string =
  'Internal link, only available in corporate network or VPN.';

const AddFavourite: React.FC<IAddFavouriteProps> = ({ storageService, link }) => {
  const [busy, setBusy] = React.useState<boolean>(false);
  const [error, setError] = React.useState<string | undefined>(undefined);
  const [success, setSuccess] = React.useState<string | undefined>(undefined);

  const title: string = link.title.trim();
  const url: string = link.url.trim();
  const description: string = link.description.trim();
  const helpInfo: string = link.helpInfo.trim();
  const isConfigured: boolean = title.length > 0 && url.length > 0;
  const showHelp: boolean = helpInfo.length > 0;

  const handleAdd = React.useCallback(async () => {
    if (!isConfigured || busy) {
      return;
    }

    setBusy(true);
    setError(undefined);
    setSuccess(undefined);

    try {
      // eslint-disable-next-line no-new
      new URL(url);
    } catch {
      setError('Configure a valid URL in the web part properties (include https://).');
      setBusy(false);
      return;
    }

    try {
      const existing: IFavouriteItem[] = await storageService.loadFavourites();
      const favourite: IFavouriteItem = normalizeFavouriteItem({
        title,
        url,
        description,
        source: 'manual'
      });
      const next: IFavouriteItem[] = stripFavouritesForStorage([...existing, favourite]);
      await storageService.saveFavourites(next);
      setSuccess('Added to your favourites.');
    } catch (err: unknown) {
      const msg: string = err instanceof Error ? err.message : String(err);
      setError(msg);
    } finally {
      setBusy(false);
    }
  }, [busy, description, isConfigured, storageService, title, url]);

  if (!isConfigured) {
    return (
      <section className={styles.addFavourite}>
        <p className={styles.emptyConfig}>Configure Title and URL in the web part properties.</p>
      </section>
    );
  }

  return (
    <section className={styles.addFavourite} aria-label="Add a favourite">
      <article className={styles.card}>
        <div className={styles.cardMain}>
          <div className={styles.cardTitleRow}>
            <a className={styles.cardLink} href={url} target="_blank" rel="noopener noreferrer">
              {title}
            </a>
            {link.internal ? (
              <TooltipHost content={INTERNAL_TOOLTIP}>
                <Icon iconName="CityNext" className={styles.cardInternalIcon} aria-label="Internal link" />
              </TooltipHost>
            ) : null}
          </div>
          {description ? <p className={styles.cardDescription}>{description}</p> : null}
        </div>

        <div className={styles.cardActions}>
          <IconButton
            className={`${styles.actionButton} ${styles.actionButtonPrimary}`}
            iconProps={{ iconName: 'Add' }}
            title="Add to my favourites"
            ariaLabel={`Add ${title} to my favourites`}
            disabled={busy}
            onClick={() => {
              handleAdd().catch(() => undefined);
            }}
          />
          {showHelp ? (
            <TooltipHost content={helpInfo}>
              <span className={styles.helpTrigger} aria-label="Help information">
                ?
              </span>
            </TooltipHost>
          ) : null}
        </div>
      </article>

      {busy ? <Spinner className={styles.feedback} size={SpinnerSize.small} label="Saving..." /> : null}

      {error ? (
        <MessageBar className={styles.feedback} messageBarType={MessageBarType.error} onDismiss={() => setError(undefined)}>
          {error}
        </MessageBar>
      ) : null}

      {success ? (
        <MessageBar className={styles.feedback} messageBarType={MessageBarType.success} onDismiss={() => setSuccess(undefined)}>
          {success}
        </MessageBar>
      ) : null}
    </section>
  );
};

export default AddFavourite;
