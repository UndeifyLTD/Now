import { z } from 'zod';

import {
  CATEGORY_FILTERS,
  PLACE_STATUSES,
  PLACE_TAGS,
  POST_AUDIENCES,
  POST_STATUSES,
  POST_TIMER_CHOICES,
  PRICE_BUCKETS,
  type AppSchema,
} from './constants.js';

export const appSchemaSchema = z.enum([
  'api',
  'admin_api',
  'app',
  'private',
  'analytics',
  'extensions',
  'public',
]);

export type AppSchemaValue = z.infer<typeof appSchemaSchema>;

export const categoryFilterSchema = z.enum(CATEGORY_FILTERS);
export const priceBucketSchema = z.enum(PRICE_BUCKETS);
export const placeStatusSchema = z.enum(PLACE_STATUSES);
export const postStatusSchema = z.enum(POST_STATUSES);
export const postAudienceSchema = z.enum(POST_AUDIENCES);
export const postTimerSchema = z.enum(POST_TIMER_CHOICES);
export const placeTagSchema = z.enum(PLACE_TAGS);

export const uuidSchema = z.string().uuid();
export const schemaNameSchema: z.ZodType<AppSchema> = appSchemaSchema;

export const memberNameSchema = z
  .string()
  .trim()
  .min(1)
  .max(80)
  .regex(/^[\p{L}\p{N} .'_-]+$/u, 'Only basic characters are allowed in a member name.');

export const handleSchema = z
  .string()
  .trim()
  .min(2)
  .max(30)
  .regex(/^[a-z0-9_]+$/i, 'Handle must be lowercase letters, numbers, or underscores.');

export const placePayloadSchema = z.object({
  name: z.string().trim().min(1).max(120),
  status: placeStatusSchema,
  price_bucket: priceBucketSchema,
  tags: z.array(placeTagSchema).max(10),
  latitude: z.number().finite().min(-90).max(90).optional(),
  longitude: z.number().finite().min(-180).max(180).optional(),
});

export const paginationSchema = z.object({
  limit: z.number().int().min(1).max(100).default(20),
  cursor: z.string().trim().max(255).optional(),
});
