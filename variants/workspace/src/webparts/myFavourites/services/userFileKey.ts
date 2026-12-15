const INVALID_FILE_CHARS: RegExp = /[\\/:*?"<>|#%&{}~]/g;

/**
 * Derives a stable, filesystem-safe key from SharePoint `loginName`.
 *
 * Uses the membership identifier (segment after the last `|`) when present — typically UPN/email.
 * Strips `DOMAIN\` prefixes, lowercases, and replaces characters invalid in SharePoint file names.
 */
export function toUserFileKey(loginName: string): string {
  let id: string = (loginName ?? '').trim();
  if (!id) {
    throw new Error('Login name is required to build the favourites file name.');
  }

  if (id.indexOf('|') >= 0) {
    const parts: string[] = id.split('|');
    id = parts[parts.length - 1] ?? id;
  }

  const backslash: number = id.indexOf('\\');
  if (backslash >= 0) {
    id = id.slice(backslash + 1);
  }

  id = id.toLowerCase().replace(INVALID_FILE_CHARS, '_').replace(/\s+/g, '_');
  id = id.replace(/_+/g, '_').replace(/^\.+|\.+$/g, '');

  if (!id) {
    throw new Error('Could not derive a valid user file key from login name.');
  }

  return id.slice(0, 120);
}

export function toUserFavouritesFileName(loginName: string): string {
  return `${toUserFileKey(loginName)}.json`;
}
