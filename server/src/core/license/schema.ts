import { z } from 'zod';

export const licenseBrandingSchema = z.object({
  name: z.string().min(1),
  phone: z.string().optional().default(''),
  address: z.string().optional().default(''),
  accent: z.string().optional(),
});

export const licenseBodySchema = z.object({
  license_id: z.string().min(1),
  client_id: z.string().min(1),
  business_name: z.string().min(1),
  issued_at: z.string().min(1),
  valid_until: z.string().nullable(),
  trial: z.boolean(),
  plan: z.string().min(1),
  max_devices: z.number().int().positive(),
  modules: z.array(z.string().min(1)).min(1),
  branding: licenseBrandingSchema,
  signature: z.string().min(1),
});

export type LicenseFile = z.infer<typeof licenseBodySchema>;
export type LicenseBranding = z.infer<typeof licenseBrandingSchema>;
