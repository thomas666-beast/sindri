import { ref, onBeforeUnmount, getCurrentInstance, type Ref } from 'vue';

// One shared WebSocket for the whole app (App.vue + ChatPage used to open
// two). Components register listeners with onMessage(); the socket lives
// until stopChatSocket() (logout) is called.

export interface WsMessage {
  id: string;
  conversation_id: string;
  author_id: string;
  body: string;
  created_at_unix: number;
  attachment?: { id: string; filename: string; content_type: string; size_bytes: number };
  client_id?: string;
  system?: boolean;
  command?: string;
}

export interface WsIncoming {
  type:
    | 'message' | 'error' | 'ack' | 'subscribed' | 'unsubscribed' | 'typing'
    | 'notification' | 'chat.unread' | 'read' | 'pong';
  conversation_id?: string;
  message?: WsMessage;
  user_id?: string;
  is_typing?: boolean;
  read_at_unix?: number;
  client_id?: string;
  notification?: any;
  error?: string;
}

export interface ChatSocket {
  connected: Ref<boolean>;
  subscribe: (convId: string) => void;
  unsubscribe: (convId: string) => void;
  send: (convId: string, body: string, clientId?: string) => boolean;
  sendTyping: (convId: string, isTyping: boolean) => boolean;
  sendRead: (convId: string) => void;
  onMessage: (fn: (msg: WsIncoming) => void) => () => void;
  onReconnect: (fn: () => void) => () => void;
  close: () => void;
}

const connected = ref(false);
let ws: WebSocket | null = null;
let started = false;
let reconnectTimer: number | null = null;
let attempts = 0;
let everConnected = false;
const listeners = new Set<(msg: WsIncoming) => void>();
const reconnectListeners = new Set<() => void>();
const subs = new Set<string>();
const readTimers = new Map<string, number>();

function raw(payload: object): boolean {
  if (ws?.readyState === WebSocket.OPEN) {
    ws.send(JSON.stringify(payload));
    return true;
  }
  return false;
}

function connect() {
  if (ws && (ws.readyState === WebSocket.OPEN || ws.readyState === WebSocket.CONNECTING)) return;
  const proto = window.location.protocol === 'https:' ? 'wss:' : 'ws:';
  ws = new WebSocket(`${proto}//${window.location.host}/api/v1/ws/chat`);

  ws.onopen = () => {
    connected.value = true;
    attempts = 0;
    for (const id of subs) raw({ type: 'subscribe', conversation_id: id });
    if (everConnected) for (const fn of reconnectListeners) fn();
    everConnected = true;
  };

  ws.onmessage = (evt) => {
    let msg: WsIncoming;
    try {
      msg = JSON.parse(evt.data);
    } catch {
      return;
    }
    for (const fn of listeners) fn(msg);
  };

  ws.onclose = () => {
    connected.value = false;
    ws = null;
    if (!started) return;
    // Retry forever with capped exponential backoff + jitter.
    attempts++;
    const delay = Math.min(1000 * 2 ** Math.min(attempts, 5), 30000) + Math.random() * 1000;
    reconnectTimer = window.setTimeout(connect, delay);
  };

  ws.onerror = () => ws?.close();
}

function onVisible() {
  if (document.visibilityState === 'visible' && started && !ws) {
    if (reconnectTimer) window.clearTimeout(reconnectTimer);
    attempts = 0;
    connect();
  }
}

/** Open the shared socket (idempotent). */
export function startChatSocket() {
  if (started) return;
  started = true;
  document.addEventListener('visibilitychange', onVisible);
  window.addEventListener('online', onVisible);
  connect();
}

/** Close the shared socket (call on logout). */
export function stopChatSocket() {
  started = false;
  everConnected = false;
  document.removeEventListener('visibilitychange', onVisible);
  window.removeEventListener('online', onVisible);
  if (reconnectTimer) window.clearTimeout(reconnectTimer);
  for (const t of readTimers.values()) window.clearTimeout(t);
  readTimers.clear();
  subs.clear();
  ws?.close();
  ws = null;
  connected.value = false;
}

export function newClientId(): string {
  return (crypto as any).randomUUID?.() ?? `c${Date.now().toString(36)}${Math.random().toString(36).slice(2)}`;
}

/**
 * Returns the shared socket. Listeners added through the returned object
 * are removed automatically when the calling component unmounts.
 */
export function useChatSocket(autoStart = true): ChatSocket {
  if (autoStart) startChatSocket();
  const owned: (() => void)[] = [];

  function onMessage(fn: (msg: WsIncoming) => void) {
    listeners.add(fn);
    const off = () => listeners.delete(fn);
    owned.push(off);
    return off;
  }

  function onReconnect(fn: () => void) {
    reconnectListeners.add(fn);
    const off = () => reconnectListeners.delete(fn);
    owned.push(off);
    return off;
  }

  function subscribe(convId: string) {
    subs.add(convId);
    raw({ type: 'subscribe', conversation_id: convId });
  }

  function unsubscribe(convId: string) {
    subs.delete(convId);
    raw({ type: 'unsubscribe', conversation_id: convId });
  }

  function send(convId: string, body: string, clientId?: string) {
    return raw({ type: 'message', conversation_id: convId, body, client_id: clientId });
  }

  function sendTyping(convId: string, isTyping: boolean) {
    return raw({ type: 'typing', conversation_id: convId, is_typing: isTyping });
  }

  // Debounced: a burst of incoming messages produces one DB write.
  function sendRead(convId: string) {
    if (readTimers.has(convId)) return;
    readTimers.set(convId, window.setTimeout(() => {
      readTimers.delete(convId);
      raw({ type: 'read', conversation_id: convId });
    }, 400));
  }

  // Only removes this component's listeners; the shared socket stays up.
  function close() {
    for (const off of owned) off();
    owned.length = 0;
  }

  if (getCurrentInstance()) onBeforeUnmount(close);

  return { connected, subscribe, unsubscribe, send, sendTyping, sendRead, onMessage, onReconnect, close };
}
