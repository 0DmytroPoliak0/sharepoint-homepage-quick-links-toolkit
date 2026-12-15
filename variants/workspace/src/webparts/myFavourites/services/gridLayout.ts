export const DEFAULT_MAX_ROWS: number = 3;

/** Column count by available grid width (matches responsive UX spec). */
export function getColumnsForWidth(width: number): number {
  if (width < 480) {
    return 3;
  }
  if (width < 768) {
    return 5;
  }
  if (width < 1024) {
    return 7;
  }
  return 9;
}

/** Coerces web part property to a positive row count (default 3). */
export function normalizeMaxRows(value: number | string | undefined): number {
  const parsed: number = typeof value === 'string' ? parseInt(value, 10) : Number(value);
  if (!Number.isFinite(parsed) || parsed < 1) {
    return DEFAULT_MAX_ROWS;
  }
  return Math.floor(parsed);
}

export function getPageSize(columnsPerRow: number, maxRows: number): number {
  const columns: number = Math.max(1, columnsPerRow);
  const rows: number = Math.max(1, maxRows);
  return columns * rows;
}

export function getPageCount(itemCount: number, pageSize: number): number {
  if (itemCount <= 0) {
    return 1;
  }
  return Math.max(1, Math.ceil(itemCount / Math.max(1, pageSize)));
}
