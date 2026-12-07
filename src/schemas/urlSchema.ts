import { z } from 'zod';
import { isSafeHttpUrl } from '@/lib/sanitize';
import { sanitizedString } from './common';

export const projectUrlSchema = z.object({
  url: z
    .string()
    .trim()
    .min(1, 'URL is required')
    .url('Please enter a valid URL')
    .refine(isSafeHttpUrl, 'URL must start with http:// or https://'),
  label: sanitizedString.pipe(z.string().max(100, 'Label must be less than 100 characters')).optional(),
});


