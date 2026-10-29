import { z } from 'zod';

import {
  CATEGORY_FILTERS,
  NOTIFICATION_TYPES,
  PLACE_STATUSES,
  PLACE_TAGS,
  POST_AUDIENCES,
  POST_STATUSES,
  POST_DELAY_MINUTES,
  POST_TIMER_CHOICES,
  PRICE_BUCKETS,
  SWITCHABLE_NOTIFICATION_TYPES,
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
export const postDelayMinutesSchema = z
  .number()
  .int()
  .min(POST_DELAY_MINUTES.min)
  .max(POST_DELAY_MINUTES.max);
export const placeTagSchema = z.enum(PLACE_TAGS);
export const notificationTypeSchema = z.enum(NOTIFICATION_TYPES);
export const switchableNotificationTypeSchema = z.enum(SWITCHABLE_NOTIFICATION_TYPES);

export const uuidSchema = z.uuid();
export const schemaNameSchema: z.ZodType<AppSchema> = appSchemaSchema;

export const memberNameSchema = z
  .string()
  .trim()
  .min(1)
  .max(80)
  .regex(/^[\p{L}\p{N} .'_-]+$/u, 'Only basic characters are allowed in a member name.');

// FR-PROF-01, matching app.members.username (DB-10): letters, numbers, dot and underscore,
// lower case, 2-30 characters, no leading, trailing or double dots.
export const handleSchema = z
  .string()
  .trim()
  .toLowerCase()
  .min(2)
  .max(30)
  .regex(
    /^[a-z0-9_](?:[a-z0-9_]|\.(?!\.))*[a-z0-9_]$/,
    'Usernames use letters, numbers, dots and underscores, and can’t start or end with a dot or have two dots in a row.',
  );

export const placePayloadSchema = z.object({
  name: z.string().trim().min(1).max(120),
  status: placeStatusSchema,
  price_bucket: priceBucketSchema,
  tags: z.array(placeTagSchema).max(10),
  latitude: z.number().min(-90).max(90).optional(),
  longitude: z.number().min(-180).max(180).optional(),
});

export const paginationSchema = z.object({
  limit: z.number().int().min(1).max(100).default(20),
  cursor: z.string().trim().max(255).optional(),
});
