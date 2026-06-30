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
    const div = document.createElement('div');
    div.appendChild(document.createTextNode(str));
    return div.innerHTML;
};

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

// --- OFFLINE QUEUE LOGIC ---
const OFFLINE_QUEUE_KEY = 'myopia_offline_queue';
const OfflineManager = {
    getQueue: () => {
        try { return JSON.parse(localStorage.getItem(OFFLINE_QUEUE_KEY) || '[]'); } catch (e) { return []; }
    },
    saveQueue: (q) => localStorage.setItem(OFFLINE_QUEUE_KEY, JSON.stringify(q)),
    addToQueue: (url, options) => {
        const queue = OfflineManager.getQueue();
        queue.push({ url, options, timestamp: Date.now(), description: options.description || 'Action' });
        OfflineManager.saveQueue(queue);
    },
    processQueue: async () => {
        const queue = OfflineManager.getQueue();
        if (queue.length === 0) return;

        showToast(`Network restored. Syncing ${queue.length} items...`, 'info');
        const remaining = [];
        let synced = 0;

        for (const req of queue) {
            try {
                // Add _isRetry flag to prevent re-queuing
                await makeApiRequest(req.url, { ...req.options, _isRetry: true });
                synced++;
            } catch (e) {
                console.error("Sync failed", e);
                // Keep in queue if network/server error (5xx), discard if client error (4xx)
                if (!e.status || e.status >= 500) remaining.push(req);
                else showToast(`Sync failed for ${req.description}: ${e.message}`, 'error');
            }
        }
        OfflineManager.saveQueue(remaining);
        if (synced > 0) {
            showToast(`Synced ${synced} items successfully.`, 'success');
            // Trigger refreshes if available globally
            if (typeof window.renderForms === 'function') window.renderForms(1, true);
            if (typeof window.renderFollowups === 'function') window.renderFollowups(1, true);
            if (typeof window.fetchForms === 'function') window.fetchForms(1);
            if (typeof window.fetchFollowups === 'function') window.fetchFollowups(1);
        }
    }
};

window.addEventListener('online', () => {
    setTimeout(OfflineManager.processQueue, 1000);
});

/**
 * Generic API Request Helper
 * @param {string} url 
 * @param {object} options 
 */
const AUTH_STORAGE_KEYS = {
    ROLE: 'userRole',
    USER: 'authUser'
};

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

const requestAccessTokenRefresh = async () => {
    if (refreshPromise) {
        return refreshPromise;
    }

    refreshPromise = (async () => {
        try {
            const response = await fetch(`${API_BASE_URL}/token/refresh/`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                credentials: 'include'
            });

            const raw = await response.text();
            let data = null;
            try { data = raw ? JSON.parse(raw) : null; } catch (e) { data = raw; }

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
        } finally {
            refreshPromise = null;
        }
    })();
    
    return refreshPromise;
};

const makeApiRequest = async (url, options = {}) => {
    const headers = { ...(options.headers || {}) };
    const method = (options.method || 'GET').toUpperCase();
    const isFormData = options.body instanceof FormData;
    const shouldAttachAuth = !options.skipAuth;

    if (!isFormData && !headers['Content-Type']) {
        headers['Content-Type'] = 'application/json';
    }

    if (!['GET', 'HEAD', 'OPTIONS', 'TRACE'].includes(method)) {
        const csrfToken = getCookie('csrftoken');
        if (csrfToken) {
            headers['X-CSRFToken'] = csrfToken;
        }
    }

    try {
        const config = { ...options, headers, credentials: 'include' };
        const response = await fetch(url, config);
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
                    redirectToLoginIfNeeded();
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
        console.error(`API Error (${url}):`, error);
        throw error;
    }
};

const logoutUser = async ({ redirectTo = '/login/', callApi = true } = {}) => {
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

    // CSRF Token if needed
    if (!['GET', 'HEAD', 'OPTIONS', 'TRACE'].includes(options.method?.toUpperCase())) {
        const csrfToken = getCookie('csrftoken');
        if (csrfToken) headers['X-CSRFToken'] = csrfToken;
        if (!(options.body instanceof FormData)) {
            headers['Content-Type'] = 'application/json';
        }
    }

    const config = { ...options, headers, credentials: 'include' };

    try {
        const response = await fetch(url, config);
        if (!response.ok) {
            if (response.status === 401) {
                redirectToLoginIfNeeded();
            }
            const errText = await response.text();
            throw new Error(`Download failed: ${response.status} ${errText}`);
        }

        const blob = await response.blob();
        const downloadUrl = window.URL.createObjectURL(blob);
        const a = document.createElement('a');
        a.href = downloadUrl;
        a.download = filename;
        document.body.appendChild(a);
        a.click();
        window.URL.revokeObjectURL(downloadUrl);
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
