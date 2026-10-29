import { createClient } from '@supabase/supabase-js';
import type { SupabaseClient } from '@supabase/supabase-js';
import type { Database } from '@now/shared';
import { Platform } from 'react-native';

import { secureSessionStorage } from './secure-session';

// The only door from the app to the server (APP-04, NFR-SEC-01): typed calls to the `api`
// functions in contracts.md section 4, never tables. The server decides who sees what.
// Nothing outside this folder may import the Supabase client (eslint.config.mjs).

type ApiFunctions = Database['api']['Functions'];
export type ApiFunction = Extract<keyof ApiFunctions, string>;
type ArgsOf<F extends ApiFunction> = ApiFunctions[F]['Args'];
type ReturnsOf<F extends ApiFunction> = ApiFunctions[F]['Returns'];

/** A refusal from the server: `code` is the standard error (PT400, PT401, PT403, PT404, PT429). */
export class ApiError extends Error {
  constructor(
    readonly code: string,
    message: string,
  ) {
    super(message);
    this.name = 'ApiError';
  }
}

// PT401 comes from our functions; PGRST301 (bad token) and PGRST303 (expired or invalid claims)
// come from PostgREST when it rejects the token before any function runs.
const SIGNED_OUT_CODES = new Set(['PT401', 'PGRST301', 'PGRST303']);

/** The server has ended this session ("log out of all devices", a ban, deletion, expiry). */
export const isSignedOut = (error: unknown) =>
  error instanceof ApiError && SIGNED_OUT_CODES.has(error.code);

type Client = SupabaseClient<Database, 'api'>;
let memberClient: Client | undefined;
let guestClient: Client | undefined;

// `unknown` because process.env is untyped in CI, which has no generated expo-env.d.ts.
function env(name: string, value: unknown): string {
  if (typeof value !== 'string' || !value) throw new Error(`${name} is not set (see app/README.md)`);
  return value;
}

// Read directly so Expo inlines them at build time; the key is the public (publishable) one.
const supabaseUrl = () => env('EXPO_PUBLIC_SUPABASE_URL', process.env.EXPO_PUBLIC_SUPABASE_URL);
const publicKey = () => env('EXPO_PUBLIC_SUPABASE_KEY', process.env.EXPO_PUBLIC_SUPABASE_KEY);

// The phone's platform, for analytics by platform (FR-POST-20; contracts.md `log_ui_events`).
// Only android or ios; the web admin console sends nothing.
const platformHeaders = (): Record<string, string> =>
  Platform.OS === 'android' || Platform.OS === 'ios' ? { 'x-now-platform': Platform.OS } : {};

function member(): Client {
  memberClient ??= createClient<Database, 'api'>(supabaseUrl(), publicKey(), {
    db: { schema: 'api' },
    global: { headers: platformHeaders() },
    auth: {
      storage: secureSessionStorage,
      autoRefreshToken: true,
      persistSession: true,
      detectSessionInUrl: false,
    },
  });
  return memberClient;
}

// Guests go through the `edge` function only (AD-27), never straight to Supabase, and their
// client never holds a session, so a guest call can't carry a member's token.
// shortcut: assumes BE-23 serves the PostgREST path under EXPO_PUBLIC_EDGE_URL; change here when BE-23 fixes its shape.
function guest(): Client {
  guestClient ??= createClient<Database, 'api'>(
    env('EXPO_PUBLIC_EDGE_URL', process.env.EXPO_PUBLIC_EDGE_URL),
    publicKey(),
    {
      db: { schema: 'api' },
      global: { headers: platformHeaders() },
      auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
    },
  );
  return guestClient;
}

type SignedOutListener = () => void;
const signedOutListeners = new Set<SignedOutListener>();

/** Called whenever the server ends the session; the data layer wipes and signs out. */
export function onSignedOut(listener: SignedOutListener): () => void {
  signedOutListeners.add(listener);
  return () => signedOutListeners.delete(listener);
}

/** Calls an `api` function as the signed-in member, or as a guest through `edge`. */
export async function call<F extends ApiFunction>(fn: F, args?: ArgsOf<F>): Promise<ReturnsOf<F>> {
  // The real token decides, not what the screen shows (NFR-SEC-01).
  const { data } = await member().auth.getSession();
  const client = data.session ? member() : guest();
  const { data: result, error } = await client.rpc(fn, args as never);
  if (error) {
    const failure = new ApiError(error.code, error.message);
    if (isSignedOut(failure)) signedOutListeners.forEach((listener) => listener());
    throw failure;
  }
  return result;
}

/** Sign-in and sign-out for APP-10. Only `auth` leaves this folder, never the client. */
export const auth = () => member().auth;
