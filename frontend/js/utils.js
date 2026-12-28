// Utility Functions Shared Across the Application

// API Base URL
// Use relative path for production. Can be overridden by global config if needed.
const API_BASE_URL = window.API_BASE_URL || '/api';

// Global Constants to avoid Magic Strings
const CONSTANTS = {
    STATUS: {
        ACTIVE: 'active',
        INACTIVE: 'inactive',
        LOCKED: 'locked',
        FLAGGED: 'flagged',
        SUBMITTED: 'submitted',
        VALIDATED: 'validated',
        DRAFT: 'draft',
        PENDING: 'pending',
        REJECTED: 'rejected',
        BLOCKED: 'blocked',
        DUE: 'Due',
        OVERDUE: 'Overdue',
        COMPLETED: 'Completed',
        SCHEDULED: 'Scheduled'
    },
    SECTIONS: {
        DASHBOARD: 'dashboard',
        PATIENTS: 'patients',
        FOLLOWUPS: 'followups',
        FORMS: 'forms',
        USERS: 'users'
    },
    FORM_STATES: {
        LIST: 'list',
        ENTRY: 'entry',
        SUCCESS: 'success'
    }
};

// Safe sessionStorage shim (avoids SecurityError in restricted contexts)
const safeSessionStorage = (() => {
    try {
        const testKey = '__ss_test__';
        window.sessionStorage.setItem(testKey, '1');
        window.sessionStorage.removeItem(testKey);
        return window.sessionStorage;
    } catch (e) {
        const memoryStore = new Map();
        return {
            getItem: (k) => (memoryStore.has(k) ? memoryStore.get(k) : null),
            setItem: (k, v) => memoryStore.set(k, String(v)),
            removeItem: (k) => memoryStore.delete(k),
            clear: () => memoryStore.clear()
        };
    }
})();
window.safeSessionStorage = safeSessionStorage;

/**
 * Escapes HTML string to prevent XSS
 * @param {string} str 
 * @returns {string}
 */
const escapeHtml = (str) => {
    if (str === null || str === undefined) return '';
    return String(str).replace(/[&<>"']/g, (ch) => ({
        '&': '&amp;',
        '<': '&lt;',
        '>': '&gt;',
        '"': '&quot;',
        "'": '&#39;',
    }[ch]));
};
window.escapeHtml = escapeHtml;

/**
 * Safely updates text content of an element if it has changed.
 * @param {string} id - Element ID
 * @param {string|number} val - Value to set
 */
const safeSetText = (id, val) => {
    const el = document.getElementById(id);
    if (el) {
        const newVal = val !== undefined ? String(val) : '--';
        if (el.textContent !== newVal) el.textContent = newVal;
    }
};

/**
 * Safe DOM Element Creator
 * @param {string} tag - HTML tag
 * @param {object} attributes - { class: '...', dataset: {...}, text: '...', ... }
 * @param {...(HTMLElement|string)} children - Child elements or text strings
 * @returns {HTMLElement}
 */
const createEl = (tag, attributes = {}, ...children) => {
    const el = document.createElement(tag);
    
    for (const [key, value] of Object.entries(attributes)) {
        if (value === null || value === undefined) continue;
        
        if (key === 'class' || key === 'className') {
            el.className = value;
        } else if (key === 'dataset') {
            for (const [dKey, dValue] of Object.entries(value)) {
                el.dataset[dKey] = dValue;
            }
        } else if (key === 'text') {
            el.textContent = value;
        } else if (key === 'html') {
            el.innerHTML = value; // Only for trusted HTML like icons
        } else if (key === 'style' && typeof value === 'object') {
            Object.assign(el.style, value);
        } else {
            el.setAttribute(key, value);
        }
    }
    
    children.forEach(child => {
        if (child === null || child === undefined) return;
        if (typeof child === 'string' || typeof child === 'number') {
            el.appendChild(document.createTextNode(child));
        } else if (child instanceof Node) {
            el.appendChild(child);
        }
    });
    
    return el;
};

/**
 * Toast Notification using SweetAlert2
 * @param {string} message - The message to display
 * @param {string} level - 'success', 'error', 'info', 'warning', 'danger'
 * @param {number} duration - Duration in ms (default 3000)
 */
const showToast = (message, level = 'error', duration = 3000) => {
    // Map custom levels to SweetAlert icons
    const iconMap = {
        'success': 'success',
        'error': 'error',
        'danger': 'error',
        'warning': 'warning',
        'info': 'info'
    };

    const icon = iconMap[level] || 'info';

    Swal.fire({
        icon: icon,
        title: message,
        toast: true,
        position: 'top-end',
        showConfirmButton: false,
        timer: duration,
        timerProgressBar: true,
        didOpen: (toast) => {
            toast.addEventListener('mouseenter', Swal.stopTimer);
            toast.addEventListener('mouseleave', Swal.resumeTimer);
        }
    });
};

/**
 * Debounce Function to limit rate of execution
 * @param {Function} func 
 * @param {number} wait 
 */
const debounce = (func, wait) => {
    let timeout;
    return function executedFunction(...args) {
        const later = () => {
            clearTimeout(timeout);
            func(...args);
        };
        clearTimeout(timeout);
        timeout = setTimeout(later, wait);
    };
};

/**
 * Get Cookie Value (useful for CSRF token)
 * @param {string} name 
 */
function getCookie(name) {
    let cookieValue = null;
    if (document.cookie && document.cookie !== '') {
        const cookies = document.cookie.split(';');
        for (let i = 0; i < cookies.length; i++) {
            const cookie = cookies[i].trim();
            if (cookie.substring(0, name.length + 1) === (name + '=')) {
                cookieValue = decodeURIComponent(cookie.substring(name.length + 1));
                break;
            }
        }
    }
    return cookieValue;
}

const AUTH_STORAGE_KEYS = {
    ROLE: 'userRole',
    USER: 'authUser'
};

const safeParseJson = (raw) => {
    try { return raw ? JSON.parse(raw) : null; }
    catch { return null; }
};

// --- OFFLINE QUEUE LOGIC (USER-SCOPED) ---
const OFFLINE_QUEUE_PREFIX = 'myopia_offline_queue:';

const normalizeOfflineOwner = (raw) => {
    const cleaned = String(raw ?? '').trim().toLowerCase().replace(/[^a-z0-9:._-]/g, '_');
    return cleaned || null;
};

const getOfflineQueueOwner = () => {
    const user = safeParseJson(localStorage.getItem(AUTH_STORAGE_KEYS.USER));
    if (!user || typeof user !== 'object') return null;

    if (user.id !== undefined && user.id !== null && String(user.id).trim() !== '') {
        return normalizeOfflineOwner(`id:${user.id}`);
    }
    if (typeof user.username === 'string' && user.username.trim()) {
        return normalizeOfflineOwner(`user:${user.username}`);
    }
    if (typeof user.email === 'string' && user.email.trim()) {
        return normalizeOfflineOwner(`email:${user.email}`);
    }
    return null;
};

const OfflineManager = {
    _isSyncing: false,
    getActiveOwner: () => getOfflineQueueOwner(),
    getStorageKey: (explicitOwner = null) => {
        const owner = explicitOwner ? normalizeOfflineOwner(explicitOwner) : getOfflineQueueOwner();
        return owner ? `${OFFLINE_QUEUE_PREFIX}${owner}` : null;
    },
    getQueue: (explicitOwner = null) => {
        const owner = explicitOwner ? normalizeOfflineOwner(explicitOwner) : getOfflineQueueOwner();
        const storageKey = owner ? `${OFFLINE_QUEUE_PREFIX}${owner}` : null;
        if (!storageKey) return [];
        try {
            const parsed = JSON.parse(localStorage.getItem(storageKey) || '[]');
            if (!Array.isArray(parsed)) return [];
            return parsed.filter((item) => item && (!item.owner || item.owner === owner));
        } catch (e) {
            return [];
        }
    },
    saveQueue: (q, explicitOwner = null) => {
        const storageKey = OfflineManager.getStorageKey(explicitOwner);
        if (!storageKey) return false;
        try {
            if (!Array.isArray(q) || q.length === 0) {
                localStorage.removeItem(storageKey);
            } else {
                localStorage.setItem(storageKey, JSON.stringify(q));
            }
            return true;
        } catch (e) {
            console.error('Failed to persist offline queue:', e);
            if (typeof showToast === 'function') {
                showToast('Browser offline storage is full. Please sync or skip the photos.', 'danger');
            }
            return false;
        }
    },

    addToQueue: (url, options = {}) => {
        const owner = getOfflineQueueOwner();
        if (!owner) {
            console.warn('Refusing to queue offline request without an authenticated user identity.');
            return false;
        }
        const sanitizedHeaders = { ...(options.headers || {}) };
        delete sanitizedHeaders['X-CSRFToken'];
        delete sanitizedHeaders['x-csrftoken'];
        delete sanitizedHeaders['Authorization'];
        delete sanitizedHeaders['authorization'];

        const queue = OfflineManager.getQueue(owner);
        queue.push({
            url,
            options: { ...options, headers: sanitizedHeaders },
            owner,
            timestamp: Date.now(),
            description: options.description || 'Action'
        });
        return OfflineManager.saveQueue(queue, owner);
    },

    processQueue: async () => {
        if (OfflineManager._isSyncing) return;
        const owner = getOfflineQueueOwner();
        if (!owner) return;

        const queue = OfflineManager.getQueue(owner);
        if (queue.length === 0) return;

        OfflineManager._isSyncing = true;
        showToast(`Network restored. Syncing ${queue.length} items...`, 'info');
        const remaining = [];
        let synced = 0;

        try {
            for (let i = 0; i < queue.length; i++) {
                const req = queue[i];
                // Never replay items if the signed-in clinician changed or logged out mid-sync.
                if (getOfflineQueueOwner() !== owner) {
                    remaining.push(...queue.slice(i));
                    break;
                }
                if (req.owner && req.owner !== owner) {
                    continue;
                }

                try {
                    // Drop any stale CSRF header saved before reconnect so makeApiRequest fetches a fresh one.
                    const replayHeaders = { ...(req.options?.headers || {}) };
                    delete replayHeaders['X-CSRFToken'];
                    delete replayHeaders['x-csrftoken'];
                    // Add _isRetry flag to prevent re-queuing
                    await makeApiRequest(req.url, { ...req.options, headers: replayHeaders, _isRetry: true });
                    synced++;
                } catch (e) {
                    console.error('Sync failed', e);
                    // Keep network/5xx and 401 auth errors so re-auth doesn't drop queued screenings
                    if (!e.status || e.status >= 500 || e.status === 401) remaining.push(req);
                    else showToast(`Sync failed for ${req.description}: ${e.message}`, 'error');
                }
            }
            OfflineManager.saveQueue(remaining, owner);
            if (synced > 0) {
                showToast(`Synced ${synced} items successfully.`, 'success');
                // Trigger refreshes if available globally
                if (typeof window.fetchForms === 'function') window.fetchForms(1);
                if (typeof window.fetchFollowups === 'function') window.fetchFollowups(1);
                if (typeof window.fetchStudents === 'function') window.fetchStudents(1);
            }
        } finally {
            OfflineManager._isSyncing = false;
        }
    }
};
window.OfflineManager = OfflineManager;

window.addEventListener('online', () => {
    setTimeout(OfflineManager.processQueue, 1000);
});

/**
 * Generic API Request Helper
 * @param {string} url 
 * @param {object} options 
 */

const getStoredAccessToken = () => null;
const getStoredRefreshToken = () => null;
const getStoredUserRole = () => (
    localStorage.getItem(AUTH_STORAGE_KEYS.ROLE)
    || safeSessionStorage.getItem(AUTH_STORAGE_KEYS.ROLE)
    || ''
).toLowerCase();

const parseJwtPayload = (token) => {
    if (!token) return null;

    try {
        const payload = token.split('.')[1];
        if (!payload) return null;

        const normalized = payload.replace(/-/g, '+').replace(/_/g, '/');
        const decoded = window.atob(normalized.padEnd(Math.ceil(normalized.length / 4) * 4, '='));
        return JSON.parse(decoded);
    } catch (error) {
        return null;
    }
};

const isTokenExpired = (token, skewSeconds = 30) => {
    const payload = parseJwtPayload(token);
    if (!payload || !payload.exp) return true;
    return payload.exp <= Math.floor(Date.now() / 1000) + skewSeconds;
};

const storeAuthSession = ({ user, role } = {}) => {
    const resolvedRole = (role || user?.role || '').toLowerCase();
    if (resolvedRole) {
        localStorage.setItem(AUTH_STORAGE_KEYS.ROLE, resolvedRole);
        safeSessionStorage.setItem(AUTH_STORAGE_KEYS.ROLE, resolvedRole);
    }

    if (user) {
        localStorage.setItem(AUTH_STORAGE_KEYS.USER, JSON.stringify(user));
    }
};

const clearClientAuthState = () => {
    localStorage.removeItem('access_token');
    localStorage.removeItem('refresh_token');
    localStorage.removeItem(AUTH_STORAGE_KEYS.ROLE);
    localStorage.removeItem(AUTH_STORAGE_KEYS.USER);
    safeSessionStorage.removeItem(AUTH_STORAGE_KEYS.ROLE);
};

const getDashboardPathForRole = (role) => role === 'admin' ? '/admin-dashboard/' : '/user-dashboard/';

const redirectAuthenticatedUser = () => {
    const role = getStoredUserRole();
    if (!role) return false;
    window.location.href = getDashboardPathForRole(role);
    return true;
};

const AUTH_ACTIVITY_KEY = 'myopia_last_activity';
const AUTH_REFRESH_LOCK_KEY = 'myopia_refresh_lock';
const AUTH_LOGOUT_EVENT_KEY = 'myopia_logout_event';
const AUTH_CHANNEL_NAME = 'myopia_auth';

const authChannel = (typeof BroadcastChannel !== 'undefined')
    ? new BroadcastChannel(AUTH_CHANNEL_NAME)
    : null;

const IDLE_TIMEOUT_MS = 15 * 60 * 1000;          // 15 minutes total idle window
const IDLE_REMINDER_START_MS = 10 * 60 * 1000;   // Remind after 10 minutes idle
const IDLE_REMINDER_COUNT = 2;                   // 2 reminders: 10:00 and 12:30
const IDLE_REMINDER_STEP_MS = (IDLE_TIMEOUT_MS - IDLE_REMINDER_START_MS) / IDLE_REMINDER_COUNT;

const formatRemainingTime = (ms) => {
    const totalSeconds = Math.max(0, Math.ceil(ms / 1000));
    const minutes = Math.floor(totalSeconds / 60);
    const seconds = totalSeconds % 60;
    return `${String(minutes).padStart(2, '0')}:${String(seconds).padStart(2, '0')}`;
};

const IdleSessionManager = (() => {
    let started = false;
    let checkTimer = null;
    let countdownTimer = null;
    let activeReminderNumber = 0; // 0 = none, 1 = first (10:00), 2 = second (12:30)
    let lastLocalWrite = 0;
    let isLoggingOut = false;

    const getLastActivity = () => {
        const stored = Number(localStorage.getItem(AUTH_ACTIVITY_KEY));
        return Number.isFinite(stored) && stored > 0 ? stored : Date.now();
    };

    const setLastActivity = (ts = Date.now(), broadcast = true) => {
        try { localStorage.setItem(AUTH_ACTIVITY_KEY, String(ts)); } catch (_) {}
        if (broadcast && authChannel) {
            try { authChannel.postMessage({ type: 'activity', ts }); } catch (_) {}
        }
    };

    const clearCountdown = () => {
        if (countdownTimer) {
            clearInterval(countdownTimer);
            countdownTimer = null;
        }
    };

    const dismissReminder = () => {
        clearCountdown();
        activeReminderNumber = 0;
        if (typeof Swal !== 'undefined' && Swal.isVisible && Swal.isVisible()) {
            const titleEl = Swal.getTitle?.();
            if (titleEl && titleEl.dataset && titleEl.dataset.idleReminder === 'true') {
                Swal.close();
            }
        }
    };

    const resetActivity = (broadcast = true) => {
        const nowTs = Date.now();
        lastLocalWrite = nowTs;
        setLastActivity(nowTs, broadcast);
        if (activeReminderNumber > 0) {
            dismissReminder();
        }
    };

    const handleUserEvent = () => {
        // Once a reminder is shown, require explicit confirmation so accidental mouse bumps
        // cannot silently bypass the reminder.
        if (activeReminderNumber > 0 || isLoggingOut) return;
        const nowTs = Date.now();
        if (nowTs - lastLocalWrite < 1000) return;
        lastLocalWrite = nowTs;
        setLastActivity(nowTs, true);
    };

    const triggerIdleLogout = async (broadcast = true) => {
        if (isLoggingOut) return;
        isLoggingOut = true;
        dismissReminder();
        stop();
        if (broadcast) {
            const ts = Date.now();
            try { localStorage.setItem(AUTH_LOGOUT_EVENT_KEY, String(ts)); } catch (_) {}
            if (authChannel) {
                try { authChannel.postMessage({ type: 'logout', reason: 'idle', ts }); } catch (_) {}
            }
        }
        await logoutUser({ redirectTo: '/login/?reason=idle', callApi: true, broadcast: false });
    };

    const showReminder = (reminderNumber) => {
        activeReminderNumber = reminderNumber;
        clearCountdown();
        const isFinal = reminderNumber >= IDLE_REMINDER_COUNT;
        const remainingAtOpen = Math.max(0, IDLE_TIMEOUT_MS - (Date.now() - getLastActivity()));

        if (typeof Swal === 'undefined') {
            const stay = confirm(
                isFinal
                    ? `Final reminder (${reminderNumber}/${IDLE_REMINDER_COUNT}): You have been idle. Stay signed in for another 15 minutes?`
                    : `Reminder (${reminderNumber}/${IDLE_REMINDER_COUNT}): You have been idle for 10 minutes. Stay signed in for another 15 minutes?`
            );
            if (stay) resetActivity(true);
            else triggerIdleLogout(true);
            return;
        }

        const heading = isFinal
            ? `Final Session Reminder (${reminderNumber} of ${IDLE_REMINDER_COUNT})`
            : `Are you still active? (Reminder ${reminderNumber} of ${IDLE_REMINDER_COUNT})`;

        Swal.fire({
            icon: isFinal ? 'warning' : 'question',
            title: heading,
            html: `<p class="mb-2">${isFinal
                ? 'Your session will close automatically due to inactivity unless you respond.'
                : 'You have been inactive for 10 minutes. Respond to extend your session by another 15 minutes.'
            }</p><div class="fw-bold fs-4 text-danger" id="idle-countdown-timer">${formatRemainingTime(remainingAtOpen)}</div><small class="text-muted">Time remaining before automatic logout</small>`,
            showDenyButton: true,
            confirmButtonText: 'Yes, stay signed in',
            denyButtonText: 'Log out now',
            confirmButtonColor: '#0d9488',
            denyButtonColor: '#6c757d',
            allowOutsideClick: false,
            allowEscapeKey: false,
            didOpen: () => {
                const titleEl = Swal.getTitle?.();
                if (titleEl && titleEl.dataset) titleEl.dataset.idleReminder = 'true';
                countdownTimer = setInterval(() => {
                    const left = IDLE_TIMEOUT_MS - (Date.now() - getLastActivity());
                    const timerEl = document.getElementById('idle-countdown-timer');
                    if (timerEl) timerEl.textContent = formatRemainingTime(left);
                    if (left <= 0) {
                        clearCountdown();
                    }
                }, 1000);
            },
            willClose: () => {
                clearCountdown();
            }
        }).then((result) => {
            if (result.isConfirmed) {
                resetActivity(true);
            } else if (result.isDenied) {
                triggerIdleLogout(true);
            }
        });
    };

    const tick = () => {
        if (!started || isLoggingOut) return;
        const elapsed = Date.now() - getLastActivity();
        if (elapsed >= IDLE_TIMEOUT_MS) {
            triggerIdleLogout(true);
            return;
        }
        if (elapsed >= IDLE_REMINDER_START_MS) {
            const reminderIdx = Math.min(
                IDLE_REMINDER_COUNT,
                Math.floor((elapsed - IDLE_REMINDER_START_MS) / IDLE_REMINDER_STEP_MS) + 1
            );
            if (reminderIdx > activeReminderNumber) {
                showReminder(reminderIdx);
            }
        } else if (activeReminderNumber > 0) {
            dismissReminder();
        }
    };

    const onCrossTabMessage = (msg) => {
        if (!msg || !msg.type) return;
        if (msg.type === 'activity' && activeReminderNumber > 0) {
            dismissReminder();
        } else if (msg.type === 'logout' && !isLoggingOut) {
            isLoggingOut = true;
            dismissReminder();
            stop();
            safeSessionStorage.clear();
            clearClientAuthState();
            window.location.href = msg.reason === 'idle' ? '/login/?reason=idle' : '/login/';
        }
    };

    const onStorageEvent = (event) => {
        if (event.key === AUTH_ACTIVITY_KEY && event.newValue && activeReminderNumber > 0) {
            const elapsed = Date.now() - Number(event.newValue);
            if (elapsed < IDLE_REMINDER_START_MS) {
                dismissReminder();
            }
        } else if (event.key === AUTH_LOGOUT_EVENT_KEY && event.newValue) {
            onCrossTabMessage({ type: 'logout', reason: 'idle' });
        }
    };

    const start = () => {
        if (started) return;
        started = true;
        isLoggingOut = false;
        if (!localStorage.getItem(AUTH_ACTIVITY_KEY)) {
            setLastActivity(Date.now(), false);
        }
        ['pointerdown', 'keydown', 'scroll', 'touchstart'].forEach((evt) => {
            window.addEventListener(evt, handleUserEvent, { passive: true });
        });
        window.addEventListener('storage', onStorageEvent);
        if (authChannel) {
            authChannel.addEventListener('message', (e) => onCrossTabMessage(e.data));
        }
        checkTimer = setInterval(tick, 1000);
        tick();
    };

    const stop = () => {
        if (!started) return;
        started = false;
        if (checkTimer) {
            clearInterval(checkTimer);
            checkTimer = null;
        }
        clearCountdown();
        ['pointerdown', 'keydown', 'scroll', 'touchstart'].forEach((evt) => {
            window.removeEventListener(evt, handleUserEvent);
        });
        window.removeEventListener('storage', onStorageEvent);
    };

    return {
        start,
        stop,
        resetActivity,
        isReminderActive: () => activeReminderNumber > 0,
        isIdlePeriod: () => started && (Date.now() - getLastActivity()) >= IDLE_REMINDER_START_MS
    };
})();

window.IdleSessionManager = IdleSessionManager;

const requirePageAccess = (expectedRole = null) => {
    const role = getStoredUserRole();

    if (!role) {
        window.location.href = '/login/';
        return false;
    }

    if (expectedRole && role && role !== expectedRole) {
        window.location.href = getDashboardPathForRole(role);
        return false;
    }

    IdleSessionManager.start();
    if (navigator.onLine && OfflineManager.getQueue().length > 0) {
        setTimeout(OfflineManager.processQueue, 1000);
    }
    return true;
};

const redirectToLoginIfNeeded = () => {
    const path = window.location.pathname || '';
    if (
        path === '/login' || path.startsWith('/login/')
        || path === '/signup' || path.startsWith('/signup/')
    ) {
        return;
    }

    clearClientAuthState();
    window.location.href = '/login/';
};

let failedQueue = [];
let isRefreshingToken = false;
let refreshPromise = null;

const processFailedQueue = (error, token = null) => {
    failedQueue.forEach(prom => {
        if (error) prom.reject(error);
        else prom.resolve(token);
    });
    failedQueue = [];
};

const withCrossTabRefreshLock = async (fn) => {
    if (navigator.locks && typeof navigator.locks.request === 'function') {
        return navigator.locks.request('myopia_token_refresh', fn);
    }
    // Fallback mutex via localStorage for browsers without Web Locks API.
    const myId = `${Date.now()}-${Math.random()}`;
    const waitUntil = Date.now() + 9000;
    while (Date.now() < waitUntil) {
        const existing = safeParseJson(localStorage.getItem(AUTH_REFRESH_LOCK_KEY));
        if (!existing || Date.now() - existing.ts > 8000) {
            localStorage.setItem(AUTH_REFRESH_LOCK_KEY, JSON.stringify({ id: myId, ts: Date.now() }));
            const verify = safeParseJson(localStorage.getItem(AUTH_REFRESH_LOCK_KEY) || '{}');
            if (verify.id === myId) {
                try {
                    return await fn();
                } finally {
                    const current = safeParseJson(localStorage.getItem(AUTH_REFRESH_LOCK_KEY) || '{}');
                    if (current.id === myId) localStorage.removeItem(AUTH_REFRESH_LOCK_KEY);
                }
            }
        }
        await new Promise((r) => setTimeout(r, 150));
    }
    const lockErr = new Error('Refresh lock held by another tab; please retry.');
    lockErr.isLockTimeout = true;
    throw lockErr
};

const requestAccessTokenRefresh = async () => {
    if (refreshPromise) {
        return refreshPromise;
    }

    refreshPromise = withCrossTabRefreshLock(async () => {
        const csrfToken = await ensureCsrfToken();
        const headers = {
            'Content-Type' : 'application/json',
            'X-Client-Type' : 'web',
        };
        if (csrfToken) headers['X-CSRFToken'] = csrfToken;
        
        const response = await fetch(`${API_BASE_URL}/token/refresh/`, {
                method: 'POST',
                headers,
                credentials: 'include'
            });

            const raw = await response.text();
            const data = safeParseJson(raw) ?? raw;
            
            if (!response.ok) {
                const error = new Error(data?.detail || data?.message || data?.error || 'Token refresh failed.');
                error.status = response.status;
                throw error;
            }

            storeAuthSession({
                user: data.user,
                role: data.role
            });

            return true;
        }).finally(() => {
            refreshPromise = null;
    });

    return refreshPromise;
};

let csrfTokenPromise = null;

const ensureCsrfToken = async () => {
    const existing = getCookie('csrftoken');
    if (existing) return existing;
    if (csrfTokenPromise) return csrfTokenPromise;

    csrfTokenPromise = (async () => {
        try {
            const resp = await fetch(`${API_BASE_URL}/csrf/`, {
                method: 'GET',
                credentials: 'include'
            });
            if (resp.ok) {
                const payload = await resp.json().catch(() => null);
                return getCookie('csrftoken') || payload?.csrfToken || null;
            }
        } catch (err) {
            console.warn('Unable to bootstrap CSRF token:', err);
        } finally {
            csrfTokenPromise = null;
        }
        return getCookie('csrftoken');
    })();

    return csrfTokenPromise;
};

const makeApiRequest = async (url, options = {}) => {
    const headers = { ...(options.headers || {}) };
    const method = (options.method || 'GET').toUpperCase();
    const isFormData = options.body instanceof FormData;
    const shouldAttachAuth = !options.skipAuth;

    if (!isFormData && !headers['Content-Type']) {
        headers['Content-Type'] = 'application/json';
    }
    if (!headers['X-Client-Type']) {
        headers['X-Client-Type'] = 'web';
    }

    if (!['GET', 'HEAD', 'OPTIONS', 'TRACE'].includes(method) && !headers['X-CSRFToken']) {
        const csrfToken = await ensureCsrfToken();
        if (csrfToken) {
            headers['X-CSRFToken'] = csrfToken;
        }
    }

    let networkFailed = false;
    try {
        const config = { ...options, headers, credentials: 'include' };
        let response;
    try {
        response = await fetch(url, config);
    } catch (fetchErr) {
        networkFailed = true;
        throw fetchErr;
    }
        const raw = await response.text();
        let data = null;
        try { data = raw ? JSON.parse(raw) : null; } catch (e) { data = raw; }

        if (response.status === 401 && shouldAttachAuth && !options._retry && !options.skipAuthRefresh) {
            if (url.includes('/token/refresh/')) {
                redirectToLoginIfNeeded();
            } else {
                if (isRefreshingToken) {
                    return new Promise((resolve, reject) => {
                        failedQueue.push({ resolve, reject });
                    }).then(() => makeApiRequest(url, { ...options, _retry: true }));
                }

                isRefreshingToken = true;

                try {
                    await requestAccessTokenRefresh();
                    processFailedQueue(null, true);
                    return makeApiRequest(url, { ...options, _retry: true });
                } catch (refreshError) {
                    processFailedQueue(refreshError, null);
                    if (!refreshError?.isLockTimeout) {
                    redirectToLoginIfNeeded();
                }
                    throw refreshError;
                } finally {
                    isRefreshingToken = false;
                }
            }
        }

        if (!response.ok) {
            let errMsg = 'API Request Failed';
            if (data) {
                if (typeof data === 'string') errMsg = data;
                else if (typeof data === 'object') {
                    errMsg = data.detail || data.message || data.error || JSON.stringify(data);
                }
            }

            const err = new Error(errMsg);
            err.status = response.status;
            throw err;
        }

        return data;

    } catch (error) {
        if (
            method === 'POST' &&
            options.description &&
            !options._isRetry &&
            !options.skipAuth &&
            networkFailed && error instanceof TypeError
        ) {
            const queued = OfflineManager.addToQueue(url, {
                method,
                headers,
                body: options.body,
                description: options.description
            });
            if (queued) {
                return {
                    status: 'queued',
                    message: 'Saved offline. Will sync automatically when reconnected.'
                };
            }
        }
        console.error(`API Error (${url}):`, error);
        throw error;
    }
};

const logoutUser = async ({ redirectTo = '/login/', callApi = true, broadcast = true } = {}) => {
    IdleSessionManager.stop();
    if (broadcast) {
        const ts = Date.now();
        try { localStorage.setItem(AUTH_LOGOUT_EVENT_KEY, String(ts)); } catch (_) {}
        if (authChannel) {
            try { authChannel.postMessage({ type: 'logout', ts }); } catch (_) {}
        }
    }
    if (callApi) {
        try {
            await makeApiRequest(`${API_BASE_URL}/logout/`, {
                method: 'POST',
                skipAuthRefresh: true
            });
        } catch (error) {
            console.warn('Logout API call failed:', error);
        }
    }

    try { localStorage.removeItem(AUTH_ACTIVITY_KEY); } catch (_) {}
    safeSessionStorage.clear();
    clearClientAuthState();

    if (redirectTo) {
        window.location.href = redirectTo;
    }
};

window.Auth = {
    clearClientAuthState,
    getStoredAccessToken,
    getStoredRefreshToken,
    getStoredUserRole,
    logoutUser,
    redirectAuthenticatedUser,
    requirePageAccess,
    storeAuthSession
};

/**
 * Helper to download files from API
 * @param {string} url 
 * @param {string} filename 
 * @param {object} options (optional fetch options)
 */
const downloadFile = async (url, filename, options = {}) => {
    const headers = { ...(options.headers || {}) };
    const method = (options.method || 'GET').toUpperCase();

    // CSRF Token if needed
    if (!['GET', 'HEAD', 'OPTIONS', 'TRACE'].includes(method)) {
        if (!headers['X-CSRFToken']) {
            const csrfToken = await ensureCsrfToken();
            if (csrfToken) headers['X-CSRFToken'] = csrfToken;
        }
        if (!(options.body instanceof FormData) && !headers['Content-Type']) {
            headers['Content-Type'] = 'application/json';
        }
    }

    const config = { ...options, headers, credentials: 'include' };

    try {
        let response = await fetch(url, config);
        if (response.status === 401 && !options._retry) {
            try {
                await requestAccessTokenRefresh();
                return downloadFile(url, filename, { ...options, _retry: true });
            } catch (refreshError) {
                redirectToLoginIfNeeded();
                throw refreshError;
            }
        }
        if (!response.ok) {
            if (response.status === 401) {
                redirectToLoginIfNeeded();
            }
            const errText = await response.text();
            throw new Error(`Download failed: ${response.status} ${errText}`);
        }

        const contentType = response.headers.get('content-type') || '';
        let blob;
        if (contentType.includes('application/json')) {
            const payload = await response.json();
            let fileUrl = payload && payload.result ? payload.result : null;

            if (!fileUrl && payload && payload.task_id) {
                for (let attempt = 0; attempt < 20; attempt++) {
                    const taskStatus = await makeApiRequest(`${API_BASE_URL}/admin/task/${encodeURIComponent(payload.task_id)}/`);
                    if (taskStatus && taskStatus.status === 'SUCCESS' && taskStatus.result) {
                        fileUrl = taskStatus.result;
                        break;
                    }
                    if (taskStatus && taskStatus.status === 'FAILURE') {
                        throw new Error(taskStatus.error || 'Export task failed.');
                    }
                    await new Promise((resolve) => setTimeout(resolve, 1000));
                }
            }

            if (!fileUrl) {
                throw new Error('Export file URL was not returned by server.');
            }

            // Cross-origin signed URLs (e.g. GCS V4 signed URLs) download directly
            // without sending cookies/CORS credentials.
            const isCrossOrigin = /^https?:\/\//i.test(fileUrl) &&
                new URL(fileUrl, window.location.origin).origin !== window.location.origin;
            if (isCrossOrigin) {
                const a = document.createElement('a');
                a.href = fileUrl;
                a.rel = 'noopener noreferrer';
                a.download = filename;
                document.body.appendChild(a);
                a.click();
                document.body.removeChild(a);
                return;
            }

            const fileResponse = await fetch(fileUrl, { credentials: 'include' });
            if (!fileResponse.ok) {
                throw new Error(`Download failed: ${fileResponse.status}`);
            }
            blob = await fileResponse.blob();
        } else {
            blob = await response.blob();
        }

        const downloadUrl = window.URL.createObjectURL(blob);
        const a = document.createElement('a');
        a.href = downloadUrl;
        a.download = filename;
        document.body.appendChild(a);
        a.click();
        setTimeout(() => window.URL.revokeObjectURL(downloadUrl), 1000);
        document.body.removeChild(a);
    } catch (error) {
        throw error;
    }
};

/**
 * Toggle Password Visibility
 * @param {string} id - Input element ID
 * @param {HTMLElement} icon - Icon element to toggle classes
 */
window.togglePassword = (id, icon) => {
    const input = document.getElementById(id);
    if (input) {
        input.type = input.type === "password" ? "text" : "password";
        if (icon) {
            icon.classList.toggle("bi-eye");
            icon.classList.toggle("bi-eye-slash");
        }
    }
};
