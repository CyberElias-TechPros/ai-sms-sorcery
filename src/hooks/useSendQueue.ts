/**
 * useSendQueue — the bulk local-send queue runner.
 *
 * Organize recipients → hand each message to the phone's own SMS/WhatsApp
 * composer via URI → user confirms on-device → next. Progress persists in
 * localStorage so an interrupted blast resumes exactly where it stopped.
 *
 * State lives at module level (external store) so every hook instance —
 * the composer that starts a run and the stepper dialog that walks it —
 * sees the same queue.
 */

import { useCallback, useRef, useState, useSyncExternalStore } from 'react';
import { useAuthStore } from '@/store/authStore';
import {
  buildDeviceUri, DeviceChannel, incrementHourlySends, openDeviceUri, smartDelay,
} from '@/lib/smsUri';

export type QueueItemStatus = 'pending' | 'opened' | 'sent' | 'skipped' | 'failed';

export interface SendQueueItem {
  messageId: string;
  name: string;
  phone: string;
  channel: DeviceChannel;
  body?: string;
  status: QueueItemStatus;
}

export interface SendQueueState {
  runId: string;
  body: string;
  items: SendQueueItem[];
  createdAt: string;
}

const STORAGE_PREFIX = 'sorcery-send-queue:';
const MAX_AGE_MS = 7 * 24 * 60 * 60 * 1000;
const listeners = new Set<() => void>();
const accountId = () => useAuthStore.getState().user?.id ?? null;
const storageKey = (id: string) => STORAGE_PREFIX + id;

export function loadActiveQueue(): SendQueueState | null {
  const id = accountId();
  if (!id) return null;
  try {
    const raw = localStorage.getItem(storageKey(id));
    if (!raw) return null;
    const queue = JSON.parse(raw) as SendQueueState;
    const created = Date.parse(queue.createdAt);
    if (!Number.isFinite(created) || created > Date.now() || Date.now() - created > MAX_AGE_MS || !Array.isArray(queue.items)) {
      localStorage.removeItem(storageKey(id));
      return null;
    }
    return queue;
  } catch { return null; }
}

export function clearActiveQueue(): void {
  const id = accountId();
  if (id) localStorage.removeItem(storageKey(id));
}

// The old, unscoped queue cannot safely be attributed to an account.
try { localStorage.removeItem('sorcery-send-queue'); } catch { /* storage unavailable */ }
let activeAccount = accountId();
let sharedQueue: SendQueueState | null = loadActiveQueue();
function emit(): void { listeners.forEach((listener) => listener()); }

useAuthStore.subscribe(() => {
  const next = accountId();
  if (next !== activeAccount) {
    activeAccount = next;
    sharedQueue = loadActiveQueue();
    emit();
  }
});

// Reflect changes from other tabs. This is not a distributed lock; users should
// only operate a given queue in one tab at a time.
if (typeof window !== 'undefined') window.addEventListener('storage', (event) => {
  if (activeAccount && event.key === storageKey(activeAccount)) {
    sharedQueue = loadActiveQueue();
    emit();
  }
});

function setSharedQueue(update: SendQueueState | null | ((q: SendQueueState | null) => SendQueueState | null)): void {
  const id = accountId();
  if (!id) return;
  sharedQueue = typeof update === 'function' ? update(sharedQueue) : update;
  try {
    if (sharedQueue) localStorage.setItem(storageKey(id), JSON.stringify(sharedQueue));
    else localStorage.removeItem(storageKey(id));
  } catch { /* storage full — in-memory state still works */ }
  emit();
}
function subscribe(listener: () => void): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}
function getSnapshot(): SendQueueState | null { return sharedQueue; }

interface StartInput {
  body: string;
  recipients: Array<{ messageId: string; name: string; phone: string; channel: DeviceChannel; body: string }>;
}

export function useSendQueue() {
  const queue = useSyncExternalStore(subscribe, getSnapshot, getSnapshot);
  const [pace, setPace] = useState(true);
  const pacingRef = useRef(false);

  const currentIndex = queue ? queue.items.findIndex((i) => i.status === 'pending' || i.status === 'opened') : -1;
  const current = queue && currentIndex >= 0 ? queue.items[currentIndex] : null;
  const done = queue ? queue.items.filter((i) => ['sent', 'skipped', 'failed'].includes(i.status)) : [];
  const remaining = queue ? queue.items.filter((i) => ['pending', 'opened'].includes(i.status)).length : 0;

  const start = useCallback((input: StartInput) => {
    if (!accountId()) throw new Error('Sign in before starting a device queue');
    if (input.recipients.length === 0) throw new Error('Select at least one message');
    if (sharedQueue?.items.some((item) => item.status === 'pending' || item.status === 'opened')) throw new Error('A device queue is already in progress');
    const items: SendQueueItem[] = input.recipients.map((r) => ({
      messageId: r.messageId,
      name: r.name,
      phone: r.phone,
      channel: r.channel,
      body: r.body,
      status: 'pending' as const,
    }));
    setSharedQueue({
      runId: crypto.randomUUID(),
      body: input.body,
      items,
      createdAt: new Date().toISOString(),
    });
  }, []);

  const updateItem = useCallback((messageId: string, status: QueueItemStatus) => {
    setSharedQueue((q) => (q ? { ...q, items: q.items.map((i) => (i.messageId === messageId ? { ...i, status } : i)) } : q));
  }, []);

  /** Open the current recipient's composer (SMS app / WhatsApp). */
  const openCurrent = useCallback(async () => {
    if (!current || pacingRef.current) return;
    pacingRef.current = true;
    try {
      // Reconstruct from the reviewed fields rather than trusting a persisted URI.
      openDeviceUri(buildDeviceUri(current.channel, current.phone, current.body ?? queue?.body ?? ""));
      updateItem(current.messageId, 'opened');
      incrementHourlySends();
      if (pace) await smartDelay(1000);
    } finally {
      pacingRef.current = false;
    }
  }, [current, queue, pace, updateItem]);

  const confirmSent = useCallback(() => {
    if (!current) return;
    updateItem(current.messageId, 'sent');
  }, [current, updateItem]);

  const skip = useCallback(() => {
    if (!current) return;
    updateItem(current.messageId, 'skipped');
  }, [current, updateItem]);

  const markFailed = useCallback(() => {
    if (!current) return;
    updateItem(current.messageId, 'failed');
  }, [current, updateItem]);

  const reset = useCallback(() => {
    setSharedQueue(null);
  }, []);

  return {
    queue, current, currentIndex, done, remaining,
    start, openCurrent, confirmSent, skip, markFailed, reset, updateItem,
    pace, setPace,
    isActive: !!queue && remaining > 0,
  };
}
