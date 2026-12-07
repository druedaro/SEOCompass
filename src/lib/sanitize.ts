import DOMPurify from 'dompurify';

export function sanitize(value: unknown): unknown {
  if (typeof value !== 'string') return value;

  let output = value;
  output = output.normalize('NFKC');
  output = output.replace(/[\u200B-\u200F\u202A-\u202E]/g, '');
  output = DOMPurify.sanitize(output);
  return typeof output === 'string' ? output : String(output);
}

/**
 * Validates that a URL uses strictly http: or https: protocol,
 * blocking dangerous schemes like javascript:, data:, vbscript:, or file:.
 */
export function isSafeHttpUrl(value: string): boolean {
  const trimmed = value.trim();
  if (!trimmed) return false;

  try {
    const parsed = new URL(trimmed);
    return parsed.protocol === 'http:' || parsed.protocol === 'https:';
  } catch {
    return false;
  }
}

/**
 * Returns a normalized safe external URL (http/https only), or null if unsafe/invalid.
 */
export function sanitizeExternalUrl(value: string | null | undefined): string | null {
  if (!value || typeof value !== 'string') return null;
  const cleaned = (sanitize(value) as string).trim();
  if (!isSafeHttpUrl(cleaned)) return null;
  return new URL(cleaned).toString();
}

export function sanitizeObject<T extends Record<string, unknown>>(obj: T): T {
  const cleaned: Record<string, unknown> = {};

  for (const key in obj) {
    cleaned[key] = sanitize(obj[key]);
  }

  return cleaned as T;
}
