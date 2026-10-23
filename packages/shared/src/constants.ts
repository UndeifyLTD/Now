export const APP_SCHEMAS = [
  'api',
  'admin_api',
  'app',
  'private',
  'analytics',
  'extensions',
] as const;

export const PUBLIC_SCHEMA = 'public' as const;

export const CATEGORY_FILTERS = [
  'all',
  'eat',
  'drinks',
  'cafes',
  'go_out',
  'outdoors',
  'free_or_cheap',
] as const;

export const PRICE_BUCKETS = ['under_10k', '10k_20k', '20k_35k', '35k_plus'] as const;

export const PLACE_STATUSES = ['live', 'pending', 'closed', 'merged', 'rejected'] as const;

export const POST_STATUSES = ['scheduled', 'held', 'live', 'hidden', 'removed', 'deleted'] as const;

export const POST_AUDIENCES = ['public', 'friends', 'list', 'picked', 'only_me'] as const;

// FR-POST-19 as amended 2026-10-22: the untouched default (about 1 hour), a custom dial in
// minutes (POST_DELAY_MINUTES), tonight, tomorrow morning, or now (api.create_post, DB-32).
export const POST_TIMER_CHOICES = [
  'default',
  'custom',
  'tonight',
  'tomorrow_morning',
  'now',
] as const;

export const POST_DELAY_MINUTES = { min: 5, max: 1440, default: 60 } as const;

export const VIBE_TAGS = ['chill', 'turn_up', 'date_spot', 'amapiano'] as const;

export const PRACTICAL_TAGS = ['dress_code', 'parking', 'noise', 'group_size'] as const;

export const PLACE_TAGS = [...VIBE_TAGS, ...PRACTICAL_TAGS] as const;

// FR-NOT-01's types a member can switch off (FR-NOT-02; api.set_notification_prefs, DB-44).
export const SWITCHABLE_NOTIFICATION_TYPES = [
  'new_follower',
  'follow_request',
  'follow_back',
  'like',
  'comment',
  'posted_near_you',
  'did_you_go',
] as const;

// Every type in the notification list (api.get_notifications, DB-44): the switchable ones, a held
// post, and security messages, which can't be switched off and ignore quiet hours.
export const NOTIFICATION_TYPES = [
  ...SWITCHABLE_NOTIFICATION_TYPES,
  'post_held',
  'new_sign_in',
  'phone_changed',
  'recovery_email_changed',
  'recovery_email_change_pending',
] as const;

export const DEFAULT_PAGINATION = { limit: 20, maxLimit: 100 } as const;

export type AppSchema = (typeof APP_SCHEMAS)[number] | typeof PUBLIC_SCHEMA;
export type CategoryFilter = (typeof CATEGORY_FILTERS)[number];
export type PriceBucket = (typeof PRICE_BUCKETS)[number];
export type PlaceStatus = (typeof PLACE_STATUSES)[number];
export type PostStatus = (typeof POST_STATUSES)[number];
export type PostAudience = (typeof POST_AUDIENCES)[number];
export type PostTimerChoice = (typeof POST_TIMER_CHOICES)[number];
export type PlaceTag = (typeof PLACE_TAGS)[number];
