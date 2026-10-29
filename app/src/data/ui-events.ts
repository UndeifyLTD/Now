import { auth, call } from './api';

// Interface events for the beta measures (APP-06; analytics plan §2; AD-15; contracts.md
// `log_ui_events`). Only these names, and only these coded values: never free text, a place, a
// member or a location (NFR-PRIV-07). The server adds the date, the platform and the member's
// keyed hash, keeps the day's first `app_opened`, and drops anything it doesn't know.
export type UiEvent =
  | { name: 'app_opened' }
  | { name: 'share_link_created' }
  | { name: 'share_in_received'; props: { source: 'tiktok' | 'instagram' } }
  | {
      name: 'share_in_resolved';
      props: { outcome: 'suggestion_picked' | 'searched' | 'place_added' | 'abandoned' };
    };

// The server takes 1 to 20 events a call, and 120 calls an hour a member.
const BATCH = 20;
// Held in memory only, never on the phone's storage; past this the oldest are dropped.
const MAX_QUEUED = 100;
const SEND_AFTER_MS = 30_000;

let queue: UiEvent[] = [];
let timer: ReturnType<typeof setTimeout> | undefined;
// One send at a time: events queued while it runs go in its next batch.
let sending = false;
// Bumped by setUiEventsOwner, so a send still running for the last owner stops after its batch.
let owner = 0;
// Whose events these are (null for a guest), and the Lagos date of their last app_opened.
let ownerId: string | null = null;
let openedOn: string | undefined;

// Lagos is UTC+1 all year, with no daylight saving.
const lagosDate = () => new Date(Date.now() + 60 * 60 * 1000).toISOString().slice(0, 10);

async function signedInMember(): Promise<string | null> {
  try {
    const { data } = await auth().getSession();
    return data.session?.user.id ?? null;
  } catch {
    return null; // not configured: only the guest path is possible
  }
}

/** Queues an event; it is sent in a batch within 30 seconds, or at once when 20 are waiting.
 * Only the owner's first app_opened of the day is queued: the server keeps no more for a member,
 * and guests share one hourly limit (APP-06 review L2). */
export function logUiEvent(event: UiEvent): void {
  if (event.name === 'app_opened') {
    if (openedOn === lagosDate()) return;
    openedOn = lagosDate();
  }
  queue.push(event);
  if (queue.length > MAX_QUEUED) queue = queue.slice(-MAX_QUEUED);
  if (queue.length >= BATCH) {
    void sendUiEvents();
  } else {
    timer ??= setTimeout(() => void sendUiEvents(), SEND_AFTER_MS);
  }
}

/** Sends everything waiting, e.g. when the app goes to the background. */
export async function sendUiEvents(): Promise<void> {
  clearTimeout(timer);
  timer = undefined;
  if (sending) return;
  sending = true;
  const sendingFor = owner;
  try {
    while (queue.length > 0 && sendingFor === owner) {
      // The session on the phone must still be the owner's, or the batch would be counted for
      // someone else (APP-06 review L1); if it isn't, the owner's events are dropped.
      if ((await signedInMember()) !== ownerId) {
        if (sendingFor === owner) queue = [];
        break;
      }
      if (sendingFor !== owner) break;
      const batch = queue.splice(0, BATCH);
      try {
        await call('log_ui_events', { p_events: batch });
      } catch {
        // Dropped, not retried: analytics never breaks or slows a feature, and the server would
        // refuse a rate-limited or malformed batch again.
      }
    }
  } finally {
    // After setUiEventsOwner the flag already belongs to the next owner.
    if (sendingFor === owner) sending = false;
  }
}

/** Starts a new owner (a member's ID, or null for a guest) and drops everything waiting, so one
 * person's events are never sent under the next person's session on a shared phone (EC-61). */
export function setUiEventsOwner(memberId: string | null): void {
  owner += 1;
  ownerId = memberId;
  openedOn = undefined;
  sending = false;
  queue = [];
  clearTimeout(timer);
  timer = undefined;
}
