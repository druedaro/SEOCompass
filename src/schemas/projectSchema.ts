import * as z from 'zod';
import { isSafeHttpUrl } from '@/lib/sanitize';
import { sanitizedString } from './common';

export const projectSchema = z.object({
  name: sanitizedString.pipe(z.string().min(3, 'Project name must be at least 3 characters').max(100)),
  description: sanitizedString.pipe(z.string().max(500)).optional(),
  domain: z
    .string()
    .trim()
    .refine((val) => val === '' || isSafeHttpUrl(val), 'Domain must be a valid http:// or https:// URL')
    .optional(),
});


