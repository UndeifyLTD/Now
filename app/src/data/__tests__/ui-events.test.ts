import { afterEach, beforeEach, describe, expect, it, jest } from '@jest/globals';

import { call } from '../api';
import { logUiEvent, sendUiEvents, setUiEventsOwner } from '../ui-events';

// The session the sign-in library holds on the phone.
const mockSession = { memberId: null as string | null };
jest.mock('../api', () => ({
  call: jest.fn(),
  auth: () => ({
    getSession: () =>
      Promise.resolve({
        data: { session: mockSession.memberId ? { user: { id: mockSession.memberId } } : null },
      }),
  }),
}));
const mockCall = call as unknown as jest.Mock<
  (fn: string, args: { p_events: unknown[] }) => Promise<unknown>
>;

const batches = () => mockCall.mock.calls.map(([, args]) => args.p_events.length);
const shared = { name: 'share_link_created' } as const;

describe('interface events (APP-06)', () => {
  beforeEach(() => {
    jest.useFakeTimers();
    mockCall.mockReset();
    mockCall.mockResolvedValue({ accepted: 1 });
    mockSession.memberId = 'member-a';
    setUiEventsOwner('member-a');
  });

  afterEach(() => {
    setUiEventsOwner(null);
    jest.useRealTimers();
  });

  it('sends a lone event within 30 seconds, through log_ui_events', async () => {
    logUiEvent({ name: 'share_in_received', props: { source: 'tiktok' } });
    expect(mockCall).not.toHaveBeenCalled();
    await jest.advanceTimersByTimeAsync(30_000);
    expect(mockCall).toHaveBeenCalledWith('log_ui_events', {
      p_events: [{ name: 'share_in_received', props: { source: 'tiktok' } }],
    });
  });

  it('sends at once when 20 are waiting, never more than 20 a call', async () => {
    for (let i = 0; i < 25; i += 1) logUiEvent(shared);
    await jest.advanceTimersByTimeAsync(0);
    expect(batches()).toEqual([20, 5]);
  });

  it('sends what is waiting when asked, e.g. when the app goes to the background', async () => {
    logUiEvent({ name: 'app_opened' });
    logUiEvent(shared);
    await sendUiEvents();
    expect(batches()).toEqual([2]);
    await jest.advanceTimersByTimeAsync(30_000);
    expect(batches()).toEqual([2]);
  });

  it("queues only the owner's first app_opened of the day", async () => {
    logUiEvent({ name: 'app_opened' });
    logUiEvent({ name: 'app_opened' });
    await sendUiEvents();
    expect(batches()).toEqual([1]);
    jest.setSystemTime(Date.now() + 24 * 60 * 60 * 1000);
    logUiEvent({ name: 'app_opened' });
    await sendUiEvents();
    expect(batches()).toEqual([1, 1]);
  });

  it('a refused or failed send is dropped, never thrown or retried', async () => {
    mockCall.mockRejectedValueOnce(new Error('PT429'));
    logUiEvent(shared);
    await expect(sendUiEvents()).resolves.toBeUndefined();
    await jest.advanceTimersByTimeAsync(60_000);
    expect(mockCall).toHaveBeenCalledTimes(1);
  });

  it('keeps at most 100 waiting, dropping the oldest', async () => {
    let finish: (value: unknown) => void = () => {};
    mockCall.mockImplementationOnce(() => new Promise((resolve) => (finish = resolve)));
    for (let i = 0; i < 20; i += 1) logUiEvent(shared); // the first send starts and waits
    await jest.advanceTimersByTimeAsync(0);
    for (let i = 0; i < 150; i += 1) logUiEvent(shared);
    finish({ accepted: 1 });
    await jest.advanceTimersByTimeAsync(0);
    expect(batches()).toEqual([20, 20, 20, 20, 20, 20]);
  });

  it("a member change drops the last owner's waiting events and stops their send", async () => {
    let finish: (value: unknown) => void = () => {};
    mockCall.mockImplementationOnce(() => new Promise((resolve) => (finish = resolve)));
    for (let i = 0; i < 30; i += 1) logUiEvent(shared); // 20 in flight, 10 waiting
    await jest.advanceTimersByTimeAsync(0);
    mockSession.memberId = 'member-b';
    setUiEventsOwner('member-b');
    finish({ accepted: 1 });
    await jest.advanceTimersByTimeAsync(60_000);
    expect(batches()).toEqual([20]);

    logUiEvent({ name: 'share_in_resolved', props: { outcome: 'searched' } }); // B sends at once
    await sendUiEvents();
    expect(mockCall).toHaveBeenLastCalledWith('log_ui_events', {
      p_events: [{ name: 'share_in_resolved', props: { outcome: 'searched' } }],
    });
  });

  it("never sends one owner's events under another session", async () => {
    logUiEvent(shared);
    mockSession.memberId = null; // the server ended A's session before the send
    await sendUiEvents();
    expect(mockCall).not.toHaveBeenCalled();
  });
});
