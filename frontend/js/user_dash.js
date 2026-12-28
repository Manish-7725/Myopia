document.addEventListener('DOMContentLoaded', function () {
    if (window.Auth && !window.Auth.requirePageAccess('user')) return;
    // --- UTILITY & API FUNCTIONS ---
    // --- STATE MANAGEMENT ---
    const state = {
        students: { page: 1, data: [], count: 0, next: null, previous: null, lastData: null },
        followups: { page: 1, data: [], count: 0, next: null, previous: null, lastData: null },
        forms: { page: 1, data: [], count: 0, next: null, previous: null, lastData: null },
        activity: { page: 1, data: [], count: 0, next: null, previous: null, lastData: null }
    };

    const PAGE_SIZE = 50;

    // --- SMALL HELPERS ---
    const $ = (id) => document.getElementById(id);
    const setText = (id, text) => { const el = $(id); if (el) el.textContent = text; };
    const setSrc = (id, src) => { const el = $(id); if (el) el.src = src; };
    const hide = (el) => { if (el) el.classList.add('d-none'); };
    const show = (el) => { if (el) el.classList.remove('d-none'); };

    const formatDate = (value) => {
        if (!value || value === 'No visits') return value === 'No visits' ? 'No visits' : '-';
        const parsed = new Date(value);
        return Number.isNaN(parsed.getTime()) ? String(value) : parsed.toLocaleDateString();
    };
    const formatTime = (value) => {
        if (!value) return '-';
        const parsed = new Date(value);
        return Number.isNaN(parsed.getTime()) ? String(value) : parsed.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
    };
    const getInputValue = (id) => $(id)?.value?.trim() || '';

    // API_BASE_URL, debounce, and showToast are now provided by utils.js

    // Use the shared makeApiRequest from utils.js, but map it to apiRequest for compatibility
    // with existing code in this file that expects (endpoint, options) signature
    const apiRequest = async (endpoint, options = {}) => {
        try {
            // Ensure endpoint doesn't start with / to avoid double slashes if API_BASE_URL ends with /
            const cleanEndpoint = endpoint.startsWith('/') ? endpoint.substring(1) : endpoint;
            const url = `${API_BASE_URL}/${cleanEndpoint}`;
            return await makeApiRequest(url, options);
        } catch (error) {
            // Error handling is now centralized in makeApiRequest, but we can re-throw 
            // if we need specific local handling (like suppressing background fetch errors)
            if (options.quiet) return null;
            throw error;
        }
    };

    // --- REAL-TIME AUTO REFRESH ---
    let refreshInterval = null;
    const REFRESH_RATE = 30000; // 30 seconds
    let isRefreshing = false; // Guard to prevent overlapping requests

    const startAutoRefresh = (activeSectionId) => {
        if (refreshInterval) clearInterval(refreshInterval);

        refreshInterval = setInterval(async () => {
            // Only refresh if tab is visible, user is not idle/reminded, and no modal is open.
            // Prevents background polling from keeping idle sessions alive indefinitely.
            if (
                document.hidden
                || isRefreshing
                || document.body.classList.contains('modal-open')
                || window.IdleSessionManager?.isIdlePeriod?.()
            ) return;

            isRefreshing = true;
            try {
                // Pass quiet=true to suppress errors during background refresh
                if (activeSectionId === CONSTANTS.SECTIONS.DASHBOARD) {
                    await renderDashboard(true);
                } else if (activeSectionId === CONSTANTS.SECTIONS.PATIENTS) {
                    await fetchData('students', state.students.page, true);
                } else if (activeSectionId === CONSTANTS.SECTIONS.FOLLOWUPS) {
                    await fetchData('followups', state.followups.page, true);
                } else if (activeSectionId === CONSTANTS.SECTIONS.FORMS) {
                    await fetchData('forms', state.forms.page, true);
                }
            } catch (e) {
                console.warn("Auto-refresh skipped due to error or network issue.");
            } finally {
                isRefreshing = false;
            }
        }, REFRESH_RATE);
    };


    // --- SPA NAVIGATION ---
    const sections = document.querySelectorAll('.spa-section');
    const navLinks = document.querySelectorAll('#sidebar .nav-link');
    const resetSectionViewport = (targetSection) => {
        // Reset whichever scroll container is active so each section starts from the top.
        window.scrollTo({ top: 0, left: 0, behavior: 'auto' });
        document.documentElement.scrollTop = 0;
        document.body.scrollTop = 0;

        const contentContainer = document.getElementById('content');
        if (contentContainer) contentContainer.scrollTop = 0;

        if (targetSection && typeof targetSection.scrollIntoView === 'function') {
            targetSection.scrollIntoView({ block: 'start', behavior: 'auto' });
        }
    };

    const showSection = async (sectionId, clickedLink) => {
        sections.forEach(section => {
            section.classList.remove('active');
            section.hidden = true;
            section.style.display = 'none';
        });
        navLinks.forEach(link => link.classList.remove('active'));
        const targetSection = document.getElementById(sectionId);
        if (targetSection) {
            targetSection.classList.add('active');
            targetSection.hidden = false;
            targetSection.style.display = 'block';
            resetSectionViewport(targetSection);
        }
        
        const sidebarLink = document.getElementById(`nav-${sectionId}-link`);
        if (sidebarLink) sidebarLink.classList.add('active');

        try {
            if (sectionId === CONSTANTS.SECTIONS.DASHBOARD) await renderDashboard();
            else if (sectionId === CONSTANTS.SECTIONS.PATIENTS) await fetchData('students');
            else if (sectionId === CONSTANTS.SECTIONS.FOLLOWUPS) await fetchData('followups');
            else if (sectionId === CONSTANTS.SECTIONS.FORMS) {
                if (window.switchFormState) window.switchFormState('list');
                await fetchData('forms');
            }

            // Start Auto Refresh for this section
            startAutoRefresh(sectionId);

        } catch (error) { /* Handled by apiRequest */ }
    };

    // --- GENERIC DATA FETCHER ---
    const renderers = {
        students: () => renderStudents(),
        followups: () => renderFollowups(),
        forms: () => renderForms(),
        activity: () => renderRecentActivity()
    };

    const endpoints = {
        students: 'user/students',
        followups: 'user/followups',
        forms: 'user/forms',
        activity: 'user/recent-activity'
    };

    const buildParams = (key, page) => {
        const params = new URLSearchParams({ page });
        if (key === 'students') {
            const search = getInputValue('patientSearchInput');
            const school = getInputValue('schoolFilter');
            const gender = getInputValue('genderFilter');
            if (search) params.append('search', search);
            if (school) params.append('school', school);
            if (gender) params.append('gender', gender);
        } else if (key === 'followups') {
            const search = getInputValue('followupSearchInput');
            const status = getInputValue('followupStatusFilter');
            if (search) params.append('search', search);
            if (status) params.append('status', status);
        } else if (key === 'forms') {
            const search = getInputValue('searchInput');
            if (search) params.append('search', search);
        } else if (key === 'activity') {
            const search = getInputValue('recentSearchInput');
            if (search) params.append('search', search);
        }
        return params;
    };

    const fetchData = async (key, page = 1, quiet = false) => {
        state[key].page = page;
        try {
            const params = buildParams(key, page);
            const data = await apiRequest(`/${endpoints[key]}/?${params.toString()}`, { quiet });

            if (!data) return;

            const signature = JSON.stringify(data);
            if (state[key].lastData === signature) return;
            state[key].lastData = signature;

            state[key].data = data.results || [];
            state[key].count = data.count;
            state[key].next = data.next;
            state[key].previous = data.previous;

            if (renderers[key]) renderers[key]();
        } catch (e) {
            console.error(`Error fetching ${key}:`, e);
            if (!quiet) showToast(`Failed to load ${key}.`, "danger");
        }
    };

    // --- RENDERING LOGIC ---
    const renderRecentActivity = () => {
            const activityBody = document.getElementById('recentActivityList');
            const pInfo = document.getElementById('recentPaginationInfo');
            const prevBtn = document.getElementById('recentPrevBtn');
            const nextBtn = document.getElementById('recentNextBtn');
            const results = state.activity.data;
            const page = state.activity.page;
            const count = state.activity.count;

            if (activityBody) {
                if (results.length === 0) {
                    activityBody.innerHTML = `<tr><td colspan="4" class="text-center text-muted py-3">No recent activity.</td></tr>`;
                    if (pInfo) pInfo.textContent = 'Showing 0 activities';
                    if (prevBtn) prevBtn.disabled = true;
                    if (nextBtn) nextBtn.disabled = true;
                } else {
                    activityBody.innerHTML = ''; // Clear old content
                    const fragment = document.createDocumentFragment();
                    results.forEach(item => {
                        const tr = createEl('tr', {
                            style: { cursor: 'pointer' },
                            dataset: { action: 'viewStudentDetails', id: item.student_id }
                        });
                        tr.appendChild(createEl('td', { class: 'ps-4 fw-medium', text: item.student_name }));
                        tr.appendChild(createEl('td', {}, createEl('span', { class: 'badge bg-light text-dark border', text: item.activity })));
                        tr.appendChild(createEl('td', { class: 'text-muted small', text: formatDate(item.date) }));
                        tr.appendChild(createEl('td', { class: 'text-end pe-4' }));
                        fragment.appendChild(tr);
                    });
                    activityBody.appendChild(fragment);

                    if (pInfo) pInfo.textContent = `Page ${page} of ${Math.ceil(count / PAGE_SIZE)}`;
                    if (prevBtn) prevBtn.disabled = !state.activity.previous;
                    if (nextBtn) nextBtn.disabled = !state.activity.next;
                }
            }
    };

    window.prevRecentPage = () => fetchData('activity', state.activity.page - 1);
    window.nextRecentPage = () => fetchData('activity', state.activity.page + 1);

    const updateNotificationsMenu = (stats) => {
        const badgeEl = document.getElementById('userNotificationBadge');
        const listEl = document.getElementById('userNotificationsList');
        if (!badgeEl || !listEl || !stats) return;

        const overdue = Number(stats.overdue_count || 0);
        const pending = Number(stats.pending_count || 0);
        const totalAlerts = overdue + pending;

        if (totalAlerts > 0) {
            badgeEl.textContent = totalAlerts > 99 ? '99+' : String(totalAlerts);
            badgeEl.classList.remove('d-none');
        } else {
            badgeEl.textContent = '0';
            badgeEl.classList.add('d-none');
        }

        listEl.innerHTML = '';
        if (overdue === 0 && pending === 0) {
            listEl.appendChild(createEl('div', {
                class: 'px-3 py-2 text-muted small',
                text: 'All follow-ups are up to date.'
            }));
            return;
        }

        if (overdue > 0) {
            listEl.appendChild(createEl('div', {
                class: 'px-3 py-2 small text-danger fw-semibold',
                text: `${overdue} overdue follow-up(s) need attention.`
            }));
        }
        if (pending > 0) {
            listEl.appendChild(createEl('div', {
                class: 'px-3 py-2 small text-primary',
                text: `${pending} upcoming follow-up(s) scheduled.`
            }));
        }
    };

    const renderDashboard = async (quiet = false) => {
        try {
            // 1. Fetch Stats & Activity in Parallel
            const [stats] = await Promise.all([
                apiRequest('/user/overview/', { quiet }),
                fetchData('activity', state.activity.page, quiet)
            ]);

            if (stats) {
                safeSetText('totalStudents', stats.total_students);
                safeSetText('followupsDue', stats.overdue_count);
                safeSetText('totalFollowups', stats.followup_count);
                safeSetText('todayEntries', stats.today_entries);
                updateNotificationsMenu(stats);
            }
        } catch (e) {
            console.error("Dashboard render failed", e);
        }
    };

    const renderStudents = () => {
            const tbody = document.getElementById('patientsTable')?.querySelector('tbody');
            const paginationInfo = document.getElementById('patientPaginationInfo');
            const prevBtn = document.getElementById('patientPrevBtn');
            const nextBtn = document.getElementById('patientNextBtn');
            const results = state.students.data;

            if (tbody) {
                if (results.length === 0) {
                    tbody.innerHTML = `<tr><td colspan="7" class="text-center text-muted py-5"><div class="d-flex flex-column align-items-center"><i class="bi bi-people text-secondary fs-1 mb-2"></i><span>No students found.</span></div></td></tr>`;
                    if (paginationInfo) paginationInfo.textContent = 'Showing 0 students';
                    if (prevBtn) prevBtn.disabled = true;
                    if (nextBtn) nextBtn.disabled = true;
                    return;
                }

                tbody.innerHTML = ''; // Clear old content
                const fragment = document.createDocumentFragment();
                results.forEach(s => {
                    const tr = createEl('tr', {
                        style: { cursor: 'pointer' },
                        dataset: { action: 'viewStudentDetails', id: s.student_id }
                    });

                    tr.appendChild(createEl('td', { class: 'ps-4' },
                        createEl('div', { class: 'fw-bold text-dark', text: s.name }),
                        createEl('small', { class: 'text-muted', text: s.student_id })
                    ));
                    tr.appendChild(createEl('td', { text: s.school_name || '--' }));
                    tr.appendChild(createEl('td', { text: String(s.age) }));
                    tr.appendChild(createEl('td', { text: s.gender }));
                    tr.appendChild(createEl('td', {}, createEl('span', { class: `badge ${getStatusBadgeClass(s.status)}`, text: s.status || 'Active' })));
                    tr.appendChild(createEl('td', {}, createEl('small', { class: 'text-muted', text: formatDate(s.last_visit) })));

                    const actionTd = createEl('td', { class: 'text-end pe-4' });
                    actionTd.addEventListener('click', (e) => {
                        if (!e.target.closest('[data-action]')) e.stopPropagation();
                    });
                    actionTd.appendChild(createEl('button', { class: 'btn btn-sm btn-white border shadow-sm text-primary', dataset: { action: 'openNewFollowup', id: s.student_id } },
                        createEl('i', { class: 'bi bi-plus-lg' })));
                    tr.appendChild(actionTd);
                    fragment.appendChild(tr);
                });
                tbody.appendChild(fragment);

                // Pagination Logic
                if (paginationInfo) paginationInfo.textContent = `Showing page ${state.students.page} of ${Math.ceil(state.students.count / PAGE_SIZE)} (${state.students.count} total)`;

                if (prevBtn) prevBtn.disabled = !state.students.previous;
                if (nextBtn) nextBtn.disabled = !state.students.next;
            }
    };

    // Global wrappers for HTML onclicks
    window.nextPatientPage = () => fetchData('students', state.students.page + 1);
    window.prevPatientPage = () => fetchData('students', state.students.page - 1);

    // Forms pagination wrappers
    window.prevPage = () => fetchData('forms', state.forms.page - 1);
    window.nextPage = () => fetchData('forms', state.forms.page + 1);

    window.applyPatientFilters = () => fetchData('students', 1);
    window.clearPatientFilters = () => {
        const searchInput = document.getElementById('patientSearchInput');
        if (searchInput) searchInput.value = '';
        const schoolFilter = document.getElementById('schoolFilter');
        if (schoolFilter) schoolFilter.value = '';
        const genderFilter = document.getElementById('genderFilter');
        if (genderFilter) genderFilter.value = '';
        fetchData('students', 1);
    };

    const renderFollowups = () => {
            const followupBody = document.getElementById('followupsTable')?.querySelector('tbody');
            const paginationInfo = document.getElementById('followupPaginationInfo');
            const prevBtn = document.getElementById('followupPrevBtn');
            const nextBtn = document.getElementById('followupNextBtn');
            const results = state.followups.data;

            if (followupBody) {
                if (results.length === 0) {
                    followupBody.innerHTML = `<tr><td colspan="6" class="text-center text-muted py-5"><div class="d-flex flex-column align-items-center"><i class="bi bi-calendar-check text-secondary fs-1 mb-2"></i><span>No follow-ups scheduled.</span></div></td></tr>`;
                    if (paginationInfo) paginationInfo.textContent = 'Showing 0 follow-ups';
                    if (prevBtn) prevBtn.disabled = true;
                    if (nextBtn) nextBtn.disabled = true;
                } else {
                    followupBody.innerHTML = '';
                    const fragment = document.createDocumentFragment();
                    results.forEach(f => {
                        const tr = createEl('tr', { style: { cursor: 'pointer' }, dataset: { action: 'viewStudentDetails', id: f.student_id } });
                        tr.appendChild(createEl('td', { class: 'ps-4', text: f.student_id }));
                        tr.appendChild(createEl('td', { text: f.student_name }));
                        tr.appendChild(createEl('td', { text: f.school_name || '--' }));
                        tr.appendChild(createEl('td', { text: formatDate(f.last_visit) }));
                        tr.appendChild(createEl('td', {}, createEl('span', { class: `badge ${getStatusBadgeClass(f.status)}`, text: f.status })));

                        const actionTd = createEl('td', { class: 'text-end pe-4' });
                        actionTd.addEventListener('click', (e) => {
                            if (!e.target.closest('[data-action]')) e.stopPropagation();
                        });
                        actionTd.appendChild(createEl('button', { class: 'btn btn-sm btn-primary', dataset: { action: 'openNewFollowup', id: f.student_id }, text: 'Start Follow-up' }));
                        tr.appendChild(actionTd);
                        fragment.appendChild(tr);
                    });
                    followupBody.appendChild(fragment);

                    // Pagination logic
                    if (paginationInfo) paginationInfo.textContent = `Showing page ${state.followups.page} of ${Math.ceil(state.followups.count / PAGE_SIZE)} (${state.followups.count} total)`;
                    if (prevBtn) prevBtn.disabled = !state.followups.previous;
                    if (nextBtn) nextBtn.disabled = !state.followups.next;
                }
            }
    };

    // Stub for applyFollowupFilters if used in HTML
    window.applyFollowupFilters = () => {
        fetchData('followups', 1);
    };

    // Global wrappers for Follow-up Pagination
    window.prevFollowupPage = () => fetchData('followups', state.followups.page - 1);
    window.nextFollowupPage = () => fetchData('followups', state.followups.page + 1);

    const renderForms = () => {
            const tbody = document.getElementById('formsTable')?.querySelector('tbody');
            const paginationInfo = document.getElementById('paginationInfo');
            const prevBtn = document.getElementById('prevBtn');
            const nextBtn = document.getElementById('nextBtn');
            const results = state.forms.data;

            if (tbody) {
                if (results.length === 0) {
                    tbody.innerHTML = `<tr><td colspan="6" class="text-center text-muted py-5"><div class="d-flex flex-column align-items-center"><i class="bi bi-journal-x text-secondary fs-1 mb-2"></i><span>No entries found.</span></div></td></tr>`;
                    if (paginationInfo) paginationInfo.textContent = 'Showing 0 entries';
                    if (prevBtn) prevBtn.disabled = true;
                    if (nextBtn) nextBtn.disabled = true;
                } else {
                    tbody.innerHTML = '';
                    const fragment = document.createDocumentFragment();
                    results.forEach(f => {
                        const tr = createEl('tr', { style: { cursor: 'pointer' }, dataset: { action: 'viewStudentDetails', id: f.student_id } });
                        tr.appendChild(createEl('td', { class: 'ps-4' }, createEl('span', { class: 'fw-medium text-dark', text: f.student_id })));
                        tr.appendChild(createEl('td', { text: formatDate(f.date_submitted || f.visit_date) }));
                        tr.appendChild(createEl('td', { text: f.student_name || f.name }));
                        tr.appendChild(createEl('td', { text: f.school_name || '--' }));
                        const rawStatus = f.status || 'submitted';
                        const statusLabel = rawStatus.charAt(0).toUpperCase() + rawStatus.slice(1);
                        tr.appendChild(createEl('td', {}, createEl('span', { class: `badge ${getStatusBadgeClass(rawStatus.toLowerCase())}`, text: statusLabel })));
                        tr.appendChild(createEl('td', { class: 'text-end pe-4' }));
                        fragment.appendChild(tr);
                    });
                    tbody.appendChild(fragment);

                    // Enable/Disable buttons based on API response
                    if (prevBtn) prevBtn.disabled = !state.forms.previous;
                    if (nextBtn) nextBtn.disabled = !state.forms.next;
                    if (paginationInfo) paginationInfo.textContent = `Showing page ${state.forms.page} of ${Math.ceil(state.forms.count / PAGE_SIZE)} (${state.forms.count} total)`;
                }
            }
    };
    window.renderForms = renderForms;
    window.fetchForms = (page = 1) => fetchData('forms', page);
    window.fetchFollowups = (page = 1) => fetchData('followups', page);
    window.fetchStudents = (page = 1) => fetchData('students', page);


    const applyUserProfileUI = (user) => {
        if (!user) return;
        const username = (user.username || '').trim() || 'Clinician';
        const rawRole = (user.role || 'user').toLowerCase();
        const roleLabel = rawRole === 'admin' ? 'Administrator' : 'Clinical Researcher';

        setText('sidebarUserName', username);
        setText('sidebarUserRole', roleLabel);
        setText('welcomeUser', `Welcome, ${username}`);

        const avatarUrl = `https://ui-avatars.com/api/?name=${encodeURIComponent(username)}&background=0ea5e9&color=fff&size=128`;
        setSrc('sidebarUserAvatar', avatarUrl);
    };

    const fetchUserProfile = async () => {
        try {
            const cachedRaw = localStorage.getItem('authUser');
            if (cachedRaw) {
                applyUserProfileUI(JSON.parse(cachedRaw));
            }
        } catch (_) { /* Ignore malformed cached profile */ }

        try {
            const user = await apiRequest('/user/profile/', { quiet: true });
            if (user && user.username) {
                applyUserProfileUI(user);
                window.Auth?.storeAuthSession({ user, role: user.role });
            }
        } catch (e) {
            console.error('Failed to fetch user profile', e);
        }
    };

    // --- EVENT DELEGATION HANDLER ---
    const actionHandlers = {
        showSection: (el) => showSection(el.dataset.target, el),
        toggleTheme: () => window.toggleTheme(),
        openEditProfile: () => window.openEditProfile(),
        submitProfileUpdate: () => window.submitProfileUpdate && window.submitProfileUpdate(),
        openNewClinicalEntry: () => window.openNewClinicalEntry(),
        openNewFollowup: (el) => {
            const studentId = el.dataset.id || '';
            if (window.openNewFollowup) window.openNewFollowup(studentId);
        },
        viewStudentDetails: (el) => {
            const studentId = el.dataset.id;
            if (window.viewStudentDetails) window.viewStudentDetails(studentId);
        },
        openImportModal: () => window.openImportModal && window.openImportModal(),
        
        // Filters
        clearPatientFilters: () => window.clearPatientFilters(),
        applyPatientFilters: () => window.applyPatientFilters(),
        
        // Pagination
        prevPatientPage: () => window.prevPatientPage(),
        nextPatientPage: () => window.nextPatientPage(),
        prevFollowupPage: () => window.prevFollowupPage(),
        nextFollowupPage: () => window.nextFollowupPage(),
        prevPage: () => window.prevPage(),
        nextPage: () => window.nextPage(),
        prevRecentPage: () => window.prevRecentPage(),
        nextRecentPage: () => window.nextRecentPage(),
    };

    document.addEventListener('click', (e) => {
        const target = e.target.closest('[data-action]');
        if (target) {
            const action = target.dataset.action;
            if (actionHandlers[action]) {
                if (target.tagName === 'A' || target.tagName === 'BUTTON') {
                    e.preventDefault();
                }
                actionHandlers[action](target);
            }
        }
    });

    // --- INITIALIZATION ---
    const init = () => {
        fetchUserProfile();

        // Attach debounced search listeners before loading the initial section
        const searchBindings = [
            { id: 'patientSearchInput', key: 'students' },
            { id: 'followupSearchInput', key: 'followups' },
            { id: 'searchInput', key: 'forms' },
            { id: 'recentSearchInput', key: 'activity' }
        ];
        searchBindings.forEach(({ id, key }) => {
            const input = document.getElementById(id);
            if (input) {
                input.addEventListener('input', debounce(() => fetchData(key, 1), 400));
            }
        });

        let initialSection = CONSTANTS.SECTIONS.DASHBOARD;
        let initialLink = document.querySelector('.nav-link.active');
        if (initialLink) {
            const onclickAttr = initialLink.getAttribute('onclick') || '';
            const sectionMatch = onclickAttr.match(/showSection\('([^']+)'/);
            if (sectionMatch) {
                initialSection = sectionMatch[1];
            }
        }
        showSection(initialSection, initialLink);
    };

    // --- GLOBAL HELPERS (for HTML onclicks) ---
    window.submitLogout = async () => {
        await window.Auth.logoutUser({ redirectTo: '/login/' });
    };

    // Make showSection global so HTML onclicks work
    window.showSection = (sectionId, el) => {
        // Find the actual element if 'this' was passed from inline onclick (which might be the div, not the link)
        let targetLink = el;

        // Close sidebar on mobile
        if (window.closeSidebar) {
            window.closeSidebar();
        }

        // Call internal function
        showSection(sectionId, targetLink);
    };

    // --- PROFILE MANAGEMENT ---
    let profileModalInstance = null;

    window.openEditProfile = async () => {
        const modalEl = document.getElementById('profileModal');
        if (!profileModalInstance) profileModalInstance = bootstrap.Modal.getOrCreateInstance(modalEl);

        // Load current profile data
        try {
            const data = await apiRequest('/user/profile/');
            if (data) {
                document.getElementById('profileEmail').value = data.email || '';
                document.getElementById('profileUsername').value = data.username || '';
                const currentPwdEl = document.getElementById('profileCurrentPassword');
                if (currentPwdEl) currentPwdEl.value = '';
                document.getElementById('profilePassword').value = ''; // Reset password field
                profileModalInstance.show();
            }
        } catch (e) {
            console.error("Failed to load profile", e);
        }
    };

    window.submitProfileUpdate = async () => {
        const username = document.getElementById('profileUsername').value.trim();
        const currentPassword = document.getElementById('profileCurrentPassword')?.value || '';
        const password = document.getElementById('profilePassword').value;

        if (!username) {
            showToast('Username is required', 'warning');
            return;
        }
        if (password && !currentPassword) {
            showToast('Current password is required to set a new password', 'warning');
            return;
        }

        const payload = { username };
        if (password) {
            payload.current_password = currentPassword;
            payload.password = password;
        }

        try {
            const res = await apiRequest('/user/profile/', {
                method: 'PUT',
                body: JSON.stringify(payload)
            });

            if (res && res.message) {
                if (res.user) {
                    applyUserProfileUI(res.user);
                    window.Auth?.storeAuthSession({ user: res.user, role: res.user.role });
                } else {
                    await fetchUserProfile();
                }
                showToast(res.message, 'success');
                profileModalInstance.hide();
                if (res.requires_reauth) {
                    setTimeout(() => window.Auth?.logoutUser({ redirectTo: '/login/' }), 1200);
                }
            }
        } catch (e) {
            console.error("Profile update failed", e);
            showToast(e.message || 'Failed to update profile', 'danger');
        }
    };

    init();
});
