import { normalizeSiteUrl, resolveStorageSiteUrl } from './sharePointUtils';

describe('sharePointUtils', () => {
  it('resolveStorageSiteUrl uses configured URL when set', () => {
    expect(
      resolveStorageSiteUrl(
        'https://contoso.sharepoint.com/sites/favourites/',
        'https://contoso.sharepoint.com/sites/home'
      )
    ).toBe('https://contoso.sharepoint.com/sites/favourites');
  });

  it('resolveStorageSiteUrl falls back to current web when empty', () => {
    expect(resolveStorageSiteUrl('', 'https://contoso.sharepoint.com/sites/home/')).toBe(
      'https://contoso.sharepoint.com/sites/home'
    );
    expect(resolveStorageSiteUrl(undefined, 'https://contoso.sharepoint.com/sites/home')).toBe(
      'https://contoso.sharepoint.com/sites/home'
    );
  });

  it('normalizeSiteUrl trims trailing slashes', () => {
    expect(normalizeSiteUrl('https://contoso.sharepoint.com/sites/a///')).toBe(
      'https://contoso.sharepoint.com/sites/a'
    );
  });
});
