import { describe, it, expect } from 'vitest';
import { sanitize, isSafeHttpUrl, sanitizeExternalUrl } from './sanitize';
import { projectSchema } from '@/schemas/projectSchema';
import { projectUrlSchema } from '@/schemas/urlSchema';

describe('Security Sanitization & URL Validation', () => {
  it('strips dangerous HTML/XSS payloads via DOMPurify', () => {
    const dirty = '<img src=x onerror=alert(1)>Hello<script>alert(2)</script>';
    const cleaned = sanitize(dirty) as string;
    expect(cleaned).not.toContain('<script');
    expect(cleaned).not.toContain('onerror');
    expect(cleaned).toContain('Hello');
  });

  it('allows only http and https protocols in isSafeHttpUrl and sanitizeExternalUrl', () => {
    expect(isSafeHttpUrl('https://seo-compass.vercel.app/')).toBe(true);
    expect(isSafeHttpUrl('http://example.com/path?q=1')).toBe(true);
    expect(isSafeHttpUrl('javascript:alert(1)')).toBe(false);
    expect(isSafeHttpUrl('JAVASCRIPT:alert(1)')).toBe(false);
    expect(isSafeHttpUrl('data:text/html,<script>alert(1)</script>')).toBe(false);
    expect(isSafeHttpUrl('vbscript:msgbox(1)')).toBe(false);

    expect(sanitizeExternalUrl('javascript:alert(1)')).toBeNull();
    expect(sanitizeExternalUrl('data:text/html,hi')).toBeNull();
    expect(sanitizeExternalUrl('https://example.com/test')).toBe('https://example.com/test');
  });

  it('rejects javascript: and data: URIs in projectSchema and projectUrlSchema', () => {
    expect(
      projectSchema.safeParse({ name: 'Valid Project', domain: 'javascript:alert(1)' }).success
    ).toBe(false);
    expect(
      projectSchema.safeParse({ name: 'Valid Project', domain: 'data:text/html,xss' }).success
    ).toBe(false);
    expect(
      projectSchema.safeParse({ name: 'Valid Project', domain: 'https://example.com' }).success
    ).toBe(true);
    expect(
      projectSchema.safeParse({ name: 'Valid Project', domain: '' }).success
    ).toBe(true);

    expect(
      projectUrlSchema.safeParse({ url: 'javascript:alert(1)', label: 'XSS' }).success
    ).toBe(false);
    expect(
      projectUrlSchema.safeParse({ url: 'https://example.com/page', label: 'Home' }).success
    ).toBe(true);
  });
});
