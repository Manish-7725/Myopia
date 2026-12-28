document.addEventListener('DOMContentLoaded', function () {
    if (window.Auth && !window.Auth.requirePageAccess('admin')) return;

    // --- UTILS ---
    const confirmAction = (message, title = 'Confirm Action', confirmText = 'Confirm', variant = 'primary') => {
        return new Promise((resolve) => {
            const modalEl = document.getElementById('confirmationModal');
            const titleEl = document.getElementById('confirmationModalTitle');
            const bodyEl = document.getElementById('confirmationModalBody');
            const confirmBtn = document.getElementById('confirmationModalConfirmBtn');

            if (!modalEl || typeof window.bootstrap === 'undefined') {
                resolve(confirm(message)); // Fallback
                return;
            }

            titleEl.textContent = title;
            bodyEl.textContent = message;
            confirmBtn.textContent = confirmText;
            confirmBtn.className = `btn btn-${variant}`;

            const modal = window.bootstrap.Modal.getOrCreateInstance(modalEl);
            let resolved = false;

            const handleConfirm = () => { resolved = true; modal.hide(); resolve(true); };
            const handleHidden = () => { if (!resolved) resolve(false); cleanup(); };
            const cleanup = () => { confirmBtn.removeEventListener('click', handleConfirm); modalEl.removeEventListener('hidden.bs.modal', handleHidden); };

            confirmBtn.addEventListener('click', handleConfirm);
            modalEl.addEventListener('hidden.bs.modal', handleHidden);
            modal.show();
        });
    };

    // --- STATE MANAGEMENT ---
    const state = {
        students: {
            page: 1,
            q: '', // Mapped to API param 'q'
            gender: '',
            status: '',
            from_date: '',
            to_date: '',
            data: [],
            count: 0,
            next: null,
            previous: null,
            pageSize: 50
        },
        users: {
            page: 1,
            search: '',
            status: '',
            data: [],
            count: 0,
            next: null,
            previous: null,
            pageSize: 50
        },
        forms: {
            page: 1,
            q: '',
            status: '',
            user: '',
            from_date: '',
            to_date: '',
            data: [],
            count: 0,
            next: null,
            previous: null,
            pageSize: 50
        },
        followups: {
            page: 1,
            q: '',
            clinician: '',
            from_date: '',
            to_date: '',
            status: '',
            school: '',
            data: [],
            count: 0,
            next: null,
            previous: null,
            pageSize: 50
        }
    };

    // --- SMALL HELPERS ---
    // DOM helpers keep lookups tidy and guard against nulls
    const $ = (id) => document.getElementById(id);
    const setText = (id, text) => { const el = $(id); if (el) el.textContent = text; };
    const setSrc = (id, src) => { const el = $(id); if (el) el.src = src; };
    const hide = (el) => { if (el) el.classList.add('d-none'); };
    const show = (el) => { if (el) el.classList.remove('d-none'); };

    const formatDate = (value) => (value ? new Date(value).toLocaleDateString() : '—');
    const formatTime = (value) => (value ? new Date(value).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }) : '—');
    const getInputValue = (id) => $(id)?.value?.trim() || '';
    const avatarUrlFor = (name) =>
        `https://ui-avatars.com/api/?name=${encodeURIComponent(name || 'User')}&background=0ea5e9&color=fff&size=128`;

    const getUserStatusVisual = (user) => {
        if (user.is_active) return { cls: 'bg-success-subtle text-success border border-success-subtle', dot: 'bg-success', label: 'Active' };
        if (user.email_verified === false) return { cls: 'bg-warning-subtle text-warning border border-warning-subtle', dot: 'bg-warning', label: 'Pending' };
        if (user.email_verified === true) return { cls: 'bg-danger-subtle text-danger border border-danger-subtle', dot: 'bg-danger', label: 'Blocked' };
        return { cls: 'bg-secondary-subtle text-secondary border border-secondary-subtle', dot: 'bg-secondary', label: 'Inactive' };
    };

    // --- API & DATA FETCHING ---
    const fetchUserProfile = async () => {
        try {
            // Fetch user data from API before accessing properties
            const user = await makeApiRequest(`${API_BASE_URL}/admin/profile/`);

            const name = user.username || 'User';
            const role = user.role || 'Admin';
            const avatarUrl = `https://ui-avatars.com/api/?name=${encodeURIComponent(name)}&background=0ea5e9&color=fff&size=128`;

            // Helper to update text content safely
            const setText = (id, text) => { const el = document.getElementById(id); if (el) el.textContent = text; };
            const setSrc = (id, src) => { const el = document.getElementById(id); if (el) el.src = src; };

            setText('sidebarUserName', name);
            setText('sidebarUserRole', role);
            setSrc('sidebarUserAvatar', avatarUrl);
            setText('navbarUserName', name);
            setText('navbarUserRole', role);
            setSrc('navbarUserAvatar', avatarUrl);
            setText('dropdownUserName', name);
            setText('dropdownUserRole', role);

        } catch (error) {
            console.error('Error fetching user profile:', error);
        }
    };

    const updateAdminNotifications = (summaryData) => {
        const badgeEl = $('adminNotificationBadge');
        const listEl = $('adminNotificationsList');
        if (!badgeEl || !listEl || !summaryData) return;

        const pendingUsers = Number(summaryData.pending_users || 0);
        const flaggedRecords = Number(summaryData.flagged_records || 0);
        const missedFollowups = Number(summaryData.missed_followups || 0);
        const totalAlerts = pendingUsers + flaggedRecords + missedFollowups;

        if (totalAlerts > 0) {
            badgeEl.textContent = totalAlerts > 99 ? '99+' : String(totalAlerts);
            badgeEl.classList.remove('d-none');
        } else {
            badgeEl.textContent = '0';
            badgeEl.classList.add('d-none');
        }

        listEl.innerHTML = '';
        if (totalAlerts === 0) {
            listEl.appendChild(createEl('div', {
                class: 'p-3 text-center text-muted small',
                text: 'No active operational alerts'
            }));
            return;
        }

        const alerts = [
            pendingUsers > 0 && { text: `${pendingUsers} pending clinician approval(s)`, target: 'users', cls: 'text-primary' },
            flaggedRecords > 0 && { text: `${flaggedRecords} flagged student/visit record(s)`, target: 'patients', cls: 'text-warning' },
            missedFollowups > 0 && { text: `${missedFollowups} overdue follow-up(s)`, target: 'followups', cls: 'text-danger' }
        ].filter(Boolean);

        alerts.forEach((item) => {
            listEl.appendChild(createEl('a', {
                href: '#',
                class: `dropdown-item small py-2 ${item.cls}`,
                dataset: { action: 'showSection', target: item.target },
                text: item.text
            }));
        });
    };

    const fetchDashboardSummary = async () => {
        try {
            const summaryData = await makeApiRequest(`${API_BASE_URL}/admin/overview/`);
            const totalUsers = summaryData.total_users ?? 0;
            const totalStudents = summaryData.total_students ?? 0;
            const activeClinicians = summaryData.active_users_today ?? 0;
            const formsToday = summaryData.forms_submitted_today ?? 0;
            const flaggedRecords = summaryData.flagged_records ?? 0;
            const completeness = summaryData.data_completeness ?? 0;
            const totalVisits = summaryData.total_visits ?? 0;
            const dueThisWeek = summaryData.due_this_week ?? 0;
            const missedFollowups = summaryData.missed_followups ?? 0;
            const followupsDue = summaryData.followups_due ?? (dueThisWeek + missedFollowups);
            const pendingUsers = summaryData.pending_users ?? 0;
            const newUsersWeek = summaryData.new_users_this_week ?? 0;
            const newStudentsWeek = summaryData.students_added_this_week ?? 0;

            setText('totalUsers', String(totalUsers));
            setText('totalUsersTrend', pendingUsers > 0 ? `${pendingUsers} pending` : `+${newUsersWeek} this wk`);
            setText('totalStudents', String(totalStudents));
            setText('studentsTrend', `+${newStudentsWeek} this week`);
            setText('activeClinicians', String(activeClinicians));
            setText('formsSubmittedToday', String(formsToday));
            setText('flaggedRecords', String(flaggedRecords));
            setText('dataCompleteness', `${completeness}%`);
            setText('dataCompletenessTrend', `${totalVisits} visits`);
            setText('followupsDue', String(followupsDue));
            setText('followupsDueTrend', `${missedFollowups} overdue • ${dueThisWeek} due`);

            updateAdminNotifications(summaryData);
        } catch (error) {
            console.error('Error in fetchDashboardSummary:', error);
        }
    };

    const renderPatientQueue = (items = []) => {
        const container = $('patientQueue');
        if (!container) return;
        container.innerHTML = '';

        if (!items.length) {
            container.append(
                createEl('div', { class: 'queue-card' },
                    createEl('div', { class: 'avatar-img rounded-3 bg-soft-purple d-flex align-items-center justify-content-center text-primary fw-bold' }, '—'),
                    createEl('div', {},
                        createEl('div', { class: 'fw-bold', text: 'No upcoming patients' }),
                        createEl('div', { class: 'text-muted small', text: 'Follow-ups scheduled will appear here.' })
                    ),
                    createEl('span', { class: 'tag info', text: 'Awaiting' })
                )
            );
            return;
        }

        items.forEach(item => {
            const initials = (item.student_name || 'NA').split(' ').map(w => w[0]).join('').slice(0, 2).toUpperCase();
            const scheduleLabel = item.next_visit_time
                ? formatTime(item.next_visit_time)
                : formatDate(item.last_visit_date);
            const priority = (item.status || '').toLowerCase();
            let tagClass = 'safe';
            let tagText = 'Routine';
            if (priority === 'flagged' || priority === 'high') { tagClass = 'alert'; tagText = 'High Priority'; }
            if (priority === 'locked') { tagClass = 'info'; tagText = 'Locked'; }

            container.append(
                createEl('div', { class: 'queue-card' },
                    createEl('div', { class: 'avatar-img rounded-3 bg-soft-blue d-flex align-items-center justify-content-center text-primary fw-bold' }, initials),
                    createEl('div', {},
                        createEl('div', { class: 'fw-bold', text: item.student_name || 'Unknown' }),
                        createEl('div', { class: 'text-muted small', text: `${item.school_name || 'School n/a'} • ${scheduleLabel}` })
                    ),
                    createEl('span', { class: `tag ${tagClass}`, text: tagText })
                )
            );
        });
    };

    const fetchPatientQueue = async () => {
        try {
            const data = await makeApiRequest(`${API_BASE_URL}/admin/followups/?status=scheduled&page_size=6`);
            renderPatientQueue(data.results || []);
        } catch (error) {
            console.error('Error fetching patient queue:', error);
            renderPatientQueue([]);
        }
    };

    const fetchPendingUsers = async () => {
        try {
            const pendingUsers = await makeApiRequest(`${API_BASE_URL}/admin/users/pending/`);
            const pendingRequestsContainer = $('pending-requests-tbody');
            const pendingRequestsCard = $('pendingRequestsCard');
            pendingRequestsContainer.innerHTML = '';

            if (pendingUsers.length === 0) {
                hide(pendingRequestsCard);
            } else {
                show(pendingRequestsCard);
                pendingUsers.forEach(user => {
                    const dataItem = createEl('div', { class: 'data-list-item', id: `pending-user-row-${user.id}` },
                        createEl('div', { class: 'data-item-main' },
                            createEl('div', { class: 'data-item-name', text: user.username }),
                            createEl('div', { class: 'data-item-details' },
                                createEl('span', { class: 'email fw-normal text-muted', text: user.email })
                            )
                        ),
                        createEl('div', { class: 'data-item-actions' },
                            createEl('button', { class: 'btn btn-sm btn-outline-success', dataset: { action: 'approveUser', id: user.id }, html: '<i class="bi bi-check-lg"></i> Approve' }),
                            createEl('button', { class: 'btn btn-sm btn-outline-danger ms-2', dataset: { action: 'rejectUser', id: user.id }, html: '<i class="bi bi-x-lg"></i> Reject' })
                        )
                    );
                    pendingRequestsContainer.appendChild(dataItem);
                });
            }
        } catch (error) {
            console.error('Error in fetchPendingUsers:', error);
        }
    };

    // --- SPA NAVIGATION ---
    const sections = document.querySelectorAll('.spa-section');
    const navLinks = document.querySelectorAll('#sidebar .nav-link');

    const resetSectionViewport = (targetSection) => {
        // Reset whichever scroll container is active so each section starts from the top.
        window.scrollTo({ top: 0, left: 0, behavior: 'auto' });
        document.documentElement.scrollTop = 0;
        document.body.scrollTop = 0;

        const contentContainer = document.getElementById('main-content');
        if (contentContainer) contentContainer.scrollTop = 0;

        if (targetSection && typeof targetSection.scrollIntoView === 'function') {
            targetSection.scrollIntoView({ block: 'start', behavior: 'auto' });
        }
    };

    const showSection = (sectionId, clickedLink) => {
        // Close sidebar on mobile if open (using centralized logic)
        if (window.closeSidebar) window.closeSidebar();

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

        if (sectionId === CONSTANTS.SECTIONS.PATIENTS) {
            fetchData('students', 1);
        } else if (sectionId === CONSTANTS.SECTIONS.DASHBOARD) {
            fetchDashboardSummary();
            fetchRecentActivity();
            fetchPatientQueue();
        } else if (sectionId === CONSTANTS.SECTIONS.USERS) {
            fetchData('users');
            fetchUserSummary();
            fetchPendingUsers();
        } else if (sectionId === CONSTANTS.SECTIONS.FORMS) {
            if (window.switchFormState) window.switchFormState('list');
            fetchData('forms');
        } else if (sectionId === CONSTANTS.SECTIONS.FOLLOWUPS) {
            fetchData('followups', 1);
        } else if (sectionId === 'recent-activity-page') { // Placeholder for dedicated activity page
            fetchRecentActivity(); // Or a specific fetchAllActivities call if implemented
        }

        if (clickedLink instanceof HTMLElement && clickedLink.closest('#sidebar .nav-link')) {
            clickedLink.classList.add('active');
        } else {
            const link = document.querySelector(`#nav-${sectionId}-link`);
            if (link) link.classList.add('active');
        }
    };

    const exportFormsData = async () => {
        await downloadCleanDataset();
    };

    // --- PROFILE MANAGEMENT ---
    let profileModalInstance = null;

    const openEditProfile = async () => {
        if (typeof window.bootstrap === 'undefined') return;
        const modalEl = document.getElementById('profileModal');
        if (!profileModalInstance) profileModalInstance = window.bootstrap.Modal.getOrCreateInstance(modalEl);

        // Load current profile data
        try {
            const data = await makeApiRequest(`${API_BASE_URL}/admin/profile/`);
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
            showToast('Failed to load profile data', 'danger');
        }
    };

    const submitProfileUpdate = async () => {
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
            const res = await makeApiRequest(`${API_BASE_URL}/admin/profile/`, {
                method: 'PUT',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify(payload)
            });

            if (res && res.message) {
                showToast(res.message, 'success');
                if (profileModalInstance) profileModalInstance.hide();
                if (res.requires_reauth) {
                    setTimeout(() => window.Auth?.logoutUser({ redirectTo: '/login/' }), 1200);
                } else {
                    fetchUserProfile(); // Refresh sidebar/navbar
                }
            }
        } catch (e) {
            console.error("Profile update failed", e);
            showToast(e.message || 'Failed to update profile', 'danger');
        }
    };

    const openPreferences = () => {
        if (typeof window.bootstrap === 'undefined') return;
        const modalEl = $('preferencesModal');
        if (modalEl) window.bootstrap.Modal.getOrCreateInstance(modalEl).show();
    };

    const formatLocalIsoDate = (dt) => {
        const y = dt.getFullYear();
        const m = String(dt.getMonth() + 1).padStart(2, '0');
        const d = String(dt.getDate()).padStart(2, '0');
        return `${y}-${m}-${d}`;
    };

    const syncExportModalControls = () => {
        const datasetType = $('exportDatasetType')?.value || 'standard';
        const formatSelect = $('exportFormat');
        if (!formatSelect) return;

        if (datasetType === 'ml-ready') {
            formatSelect.value = 'csv';
            formatSelect.disabled = true;
        } else {
            formatSelect.disabled = false;
        }
    };

    const applyExportQuickRange = (preset) => {
        const fromEl = $('exportDateFrom');
        const toEl = $('exportDateTo');
        if (!fromEl || !toEl) return;

        const nowDate = new Date();
        const today = new Date(nowDate.getFullYear(), nowDate.getMonth(), nowDate.getDate());
        let fromDate = null;
        let toDate = new Date(today);

        switch (preset) {
            case 'today':
                fromDate = new Date(today);
                break;
            case '7days':
                fromDate = new Date(today);
                fromDate.setDate(today.getDate() - 6);
                break;
            case '30days':
                fromDate = new Date(today);
                fromDate.setDate(today.getDate() - 29);
                break;
            case 'thisMonth':
                fromDate = new Date(today.getFullYear(), today.getMonth(), 1);
                break;
            case 'lastMonth':
                fromDate = new Date(today.getFullYear(), today.getMonth() - 1, 1);
                toDate = new Date(today.getFullYear(), today.getMonth(), 0);
                break;
            case 'all':
                fromEl.value = '';
                toEl.value = '';
                return;
            default:
                return;
        }

        fromEl.value = formatLocalIsoDate(fromDate);
        toEl.value = formatLocalIsoDate(toDate);
    };

    $('exportDatasetType')?.addEventListener('change', syncExportModalControls);
    $('exportQuickRange')?.addEventListener('change', (e) => applyExportQuickRange(e.target.value));

    const downloadCleanDataset = async () => {
        try {
            const datasetType = $('exportDatasetType')?.value || 'standard';
            const isMlReady = datasetType === 'ml-ready';
            const format = isMlReady ? 'csv' : ($('exportFormat')?.value || 'excel');
            const dateFrom = $('exportDateFrom')?.value || '';
            const dateTo = $('exportDateTo')?.value || '';
            const selectedSections = Array.from(
                document.querySelectorAll('#exportDataModal .form-check-input:checked')
            ).map(el => el.value).filter(Boolean);

            if (selectedSections.length === 0) {
                showToast('Select at least one clinical section to export.', 'warning');
                return;
            }

            const params = new URLSearchParams();
            params.append('format', format);
            if (dateFrom) params.append('from_date', dateFrom);
            if (dateTo) params.append('to_date', dateTo);
            if (selectedSections.length < 6) {
                params.append('sections', selectedSections.join(','));
            }

            const endpoint = isMlReady ? '/admin/export/ml-ready/' : '/admin/export/excel/';
            const filename = isMlReady
                ? 'Anonymized_ML_Export.csv'
                : `Study_Export.${format === 'csv' ? 'csv' : 'xlsx'}`;

            showToast('Preparing download...', 'info');
            await downloadFile(`${API_BASE_URL}${endpoint}?${params.toString()}`, filename, { method: 'GET' });
            const modalEl = $('exportDataModal');
            if (modalEl && window.bootstrap) {
                window.bootstrap.Modal.getInstance(modalEl)?.hide();
            }
            showToast('Download started successfully.', 'success');

        } catch (error) {
            console.error('Download Error:', error);
            showToast('Failed to download dataset. ' + error.message, 'danger');
        }
    };

    navLinks.forEach(link => {
        const sectionId = link.id.replace('nav-', '').replace('-link', '');
        if (document.getElementById(sectionId)) {
            link.addEventListener('click', (e) => {
                e.preventDefault();
                showSection(sectionId, link);
            });
        }
    });

    // --- USER MANAGEMENT ---

    const renderUsers = () => {
        const usersTableBody = document.getElementById('usersTableBody');
        usersTableBody.innerHTML = '';
        const fragment = document.createDocumentFragment();
        const users = state.users.data;

        if (users.length === 0) {
            usersTableBody.appendChild(createEl('tr', {}, createEl('td', { colspan: 6, class: 'text-center py-5 text-muted', text: 'No users found.' })));
        } else {
            users.forEach(user => {
                const row = createEl('tr', { id: `user-row-${user.id}` });

                const { cls: statusBadgeClass, dot: statusDotClass, label: statusText } = getUserStatusVisual(user);
                const avatarUrl = avatarUrlFor(user.full_name || user.username);

                // Checkbox
                row.appendChild(createEl('td', { class: 'ps-4 mobile-card-select' },
                    createEl('div', { class: 'form-check' },
                        createEl('input', { class: 'form-check-input user-checkbox', type: 'checkbox', value: user.id })
                    )
                ));

                // User Info
                row.appendChild(createEl('td', { dataset: { label: 'User' } },
                    createEl('div', { class: 'd-flex align-items-center' },
                        createEl('img', { src: avatarUrl, class: 'rounded-circle avatar-img me-3 border border-white shadow-sm', alt: '' }),
                        createEl('div', {},
                            createEl('span', { class: 'cell-label text-sm', dataset: { action: 'editUser', id: user.id }, style: { cursor: 'pointer' }, text: user.full_name || user.username }),
                            createEl('span', { class: 'cell-sub', text: user.email })
                        )
                    )
                ));

                // Status
                row.appendChild(createEl('td', { dataset: { label: 'Status' } },
                    createEl('span', { class: `badge rounded-pill fw-normal d-inline-flex align-items-center px-2 py-1 ${statusBadgeClass}` },
                        createEl('span', { class: `rounded-circle me-1 ${statusDotClass}`, style: { width: '6px', height: '6px' } }),
                        statusText
                    )
                ));

                // Role
                row.appendChild(createEl('td', { dataset: { label: 'Role' } },
                    createEl('span', { class: 'cell-label', text: user.role || 'User' })
                ));

                // Last Login
                row.appendChild(createEl('td', { class: 'd-none d-md-table-cell', dataset: { label: 'Last Login' } },
                    createEl('div', {},
                        createEl('span', { class: 'cell-label', text: user.last_login ? formatDate(user.last_login) : 'Never' }),
                        createEl('span', { class: 'cell-sub', text: user.last_login ? 'Last login' : '' })
                    )
                ));

                // Actions
                row.appendChild(createEl('td', { class: 'text-end pe-4 mobile-card-actions' },
                    createEl('div', { class: 'd-flex justify-content-end gap-2' },
                        createEl('button', { class: 'btn btn-link p-0 action-btn', dataset: { action: 'editUser', id: user.id }, 'aria-label': 'Edit user', html: '<i class="bi bi-pencil"></i>' }),
                        createEl('button', { class: 'btn btn-link p-0 action-btn delete', dataset: { action: 'deleteUser', id: user.id }, 'aria-label': 'Delete user', html: '<i class="bi bi-trash"></i>' })
                    )
                ));

                fragment.appendChild(row);
            });
            usersTableBody.appendChild(fragment);
        }

        // Pagination Logic
        const page = state.users.page;
        const count = state.users.count;
        const pageSize = state.users.pageSize;
        const start = count > 0 ? (page - 1) * pageSize + 1 : 0;
        const end = Math.min(page * pageSize, count);

        const paginationInfo = document.getElementById('userPaginationInfo');
        if (paginationInfo) paginationInfo.textContent = `Showing ${start}-${end} of ${count} users`;

        const prevBtn = document.getElementById('userPrevBtn');
        const nextBtn = document.getElementById('userNextBtn');
        if (prevBtn) prevBtn.disabled = !state.users.previous;
        if (nextBtn) nextBtn.disabled = !state.users.next;
    };

    // --- GENERIC DATA FETCHER ---
    const renderers = {
        students: () => renderStudents(),
        users: () => renderUsers(),
        forms: () => renderForms(),
        followups: () => renderFollowups()
    };

    const endpoints = {
        students: 'admin/students',
        users: 'admin/users',
        forms: 'admin/forms',
        followups: 'admin/followups'
    };

    const buildParamsFromState = (key, page) => {
        const params = new URLSearchParams({ page });
        const internalKeys = ['data', 'count', 'next', 'previous', 'pageSize', 'page'];
        Object.keys(state[key]).forEach((paramKey) => {
            const value = state[key][paramKey];
            if (!internalKeys.includes(paramKey) && value) {
                params.append(paramKey, value);
            }
        });
        return params;
    };

    const fetchData = async (key, page = 1) => {
        state[key].page = page;
        try {
            const params = buildParamsFromState(key, page);
            const data = await makeApiRequest(`${API_BASE_URL}/${endpoints[key]}/?${params.toString()}`);

            state[key].data = data.results;
            state[key].count = data.count;
            state[key].next = data.next;
            state[key].previous = data.previous;
            if (data.page_size) state[key].pageSize = data.page_size;

            if (renderers[key]) renderers[key]();
        } catch (error) {
            console.error(`Error fetching ${key}:`, error);
            showToast(`Failed to load ${key}.`, 'danger');
        }
    };

    // Pagination Wrappers
    const prevUserPage = () => { if (state.users.page > 1) fetchData('users', state.users.page - 1); };
    const nextUserPage = () => fetchData('users', state.users.page + 1);
    const prevPatientPage = () => { if (state.students.page > 1) fetchData('students', state.students.page - 1); };
    const nextPatientPage = () => fetchData('students', state.students.page + 1);
    const prevFormsPage = () => { if (state.forms.page > 1) fetchData('forms', state.forms.page - 1); };
    const nextFormsPage = () => fetchData('forms', state.forms.page + 1);
    const prevFollowupPage = () => { if (state.followups.page > 1) fetchData('followups', state.followups.page - 1); };
    const nextFollowupPage = () => fetchData('followups', state.followups.page + 1);

    document.getElementById('userStatusFilter').addEventListener('change', function () {
        state.users.status = this.value;
        fetchData('users', 1);
    });

    const handleCreateUser = async (event) => {
        event.preventDefault();
        const form = event.target;
        const formData = new FormData(form);
        const data = Object.fromEntries(formData.entries());

        // Backend looks for 'role' string to determine permissions
        // data.is_staff is calculated on backend

        try {
            await makeApiRequest(`${API_BASE_URL}/admin/users/`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify(data),
            });

            showToast('User created successfully!', 'success');
            form.reset();
            if (window.bootstrap) {
                const modal = window.bootstrap.Modal.getInstance(document.getElementById('addUserModal'));
                if (modal) modal.hide();
            }
            fetchData('users');
            fetchUserSummary();
        } catch (error) {
            console.error('Error creating user:', error);
            showToast(error.message || 'Failed to create user', 'danger');
        }
    };

    const handleCreateAdmin = async (event) => {
        event.preventDefault();
        const form = event.target;
        const formData = new FormData(form);
        const data = Object.fromEntries(formData.entries());

        // Force role to Admin
        data.role = 'Admin';

        try {
            await makeApiRequest(`${API_BASE_URL}/admin/users/`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify(data),
            });

            showToast('Admin created successfully!', 'success');
            form.reset();
            if (window.bootstrap) {
                const modal = window.bootstrap.Modal.getInstance(document.getElementById('addAdminModal'));
                if (modal) modal.hide();
            }
            fetchData('users');
            fetchUserSummary();
        } catch (error) {
            console.error('Error creating admin:', error);
            showToast(error.message || 'Failed to create admin', 'danger');
        }
    };

    const openResetPasswordModal = (userId, username) => {
        document.getElementById('resetPasswordUserId').value = userId;
        document.getElementById('resetPasswordUsername').textContent = username;
        if (window.bootstrap) {
            const modal = window.bootstrap.Modal.getOrCreateInstance(document.getElementById('resetPasswordModal'));
            modal.show();
        }
    };

    const handleResetPassword = async (event) => {
        event.preventDefault();
        const form = event.target;
        const formData = new FormData(form);
        const userId = formData.get('userId');
        const newPassword = formData.get('new_password');
        const confirmPassword = formData.get('confirm_password');

        if (newPassword !== confirmPassword) {
            showToast('Passwords do not match.', 'warning');
            return;
        }

        try {
            await makeApiRequest(`${API_BASE_URL}/admin/user/${userId}/reset-password/`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ new_password: newPassword })
            });

            showToast('Password reset successfully.', 'success');
            form.reset();
            if (window.bootstrap) {
                const modal = window.bootstrap.Modal.getInstance(document.getElementById('resetPasswordModal'));
                if (modal) modal.hide();
            }
        } catch (error) {
            console.error('Error resetting password:', error);
            showToast(error.message || 'Failed to reset password', 'danger');
        }
    };


    const editUser = async (userId) => {
        try {
            const user = await makeApiRequest(`${API_BASE_URL}/admin/users/${userId}/`);

            document.getElementById('editUserId').value = user.id;
            document.getElementById('editUserUsername').value = user.username;
            document.getElementById('editUserFirstName').value = user.first_name;
            document.getElementById('editUserLastName').value = user.last_name;
            document.getElementById('editUserEmail').value = user.email;

            // Capitalize role to match select options (admin -> Admin, user -> User)
            const roleVal = user.role ? user.role.charAt(0).toUpperCase() + user.role.slice(1) : 'User';
            document.getElementById('editUserRole').value = roleVal;
            document.getElementById('editUserIsActive').checked = user.is_active;

            if (window.bootstrap) {
                const modalEl = document.getElementById('editUserModal');
                const editUserModal = window.bootstrap.Modal.getOrCreateInstance(modalEl);
                editUserModal.show();
            }
        } catch (error) {
            console.error('Error fetching user for edit:', error);
            showToast('Failed to load user data for editing.', 'danger');
        }
    };

    document.getElementById('editUserForm').addEventListener('submit', async function (e) {
        e.preventDefault();
        const userId = document.getElementById('editUserId').value;
        const payload = {
            first_name: document.getElementById('editUserFirstName').value,
            last_name: document.getElementById('editUserLastName').value,
            email: document.getElementById('editUserEmail').value,
            role: document.getElementById('editUserRole').value,
            is_active: document.getElementById('editUserIsActive').checked ? 1 : 0,
        };

        // Handle role change to is_staff
        if (payload.role === 'Admin') {
            payload.is_staff = 1;
        } else {
            payload.is_staff = 0;
        }

        try {
            await makeApiRequest(`${API_BASE_URL}/admin/users/${userId}/`, {
                method: 'PATCH',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify(payload)
            });

            showToast(`User ${payload.first_name} ${payload.last_name} updated successfully.`, 'success');

            if (window.bootstrap) {
                const editUserModal = window.bootstrap.Modal.getInstance(document.getElementById('editUserModal'));
                if (editUserModal) editUserModal.hide();
            }

            fetchData('users', state.users.page);
            fetchUserSummary();
        } catch (error) {
            console.error('Error saving user edits:', error);
            showToast('Failed to update user. ' + error.message, 'danger');
        }
    });

    const approveUser = async (userId) => {
        if (!await confirmAction(`Are you sure you want to approve user ID: ${userId}?`, 'Approve User', 'Approve', 'success')) return;
        try {
            await makeApiRequest(`${API_BASE_URL}/admin/users/${userId}/approve/`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({})
            });
            showToast(`User ID: ${userId} approved and activated successfully.`, 'success');
            fetchData('users', state.users.page);
            fetchUserSummary();
            fetchPendingUsers();
        } catch (error) {
            console.error('Error in approveUser:', error);
            showToast(error.message || 'Failed to approve user.', 'danger');
        }
    };

    const rejectUser = async (userId) => {
        if (!await confirmAction(`Are you sure you want to reject user ID: ${userId}? This will delete the user.`, 'Reject User', 'Reject', 'danger')) return;
        try {
            await makeApiRequest(`${API_BASE_URL}/admin/users/${userId}/reject/`, {
                method: 'DELETE',
                headers: { 'Content-Type': 'application/json' },
            });
            showToast(`User ID: ${userId} has been rejected and removed.`, 'success');
            fetchData('users', state.users.page);
            fetchUserSummary();
            fetchPendingUsers();
        } catch (error) {
            console.error('Error in rejectUser:', error);
            showToast(error.message || 'Failed to reject user.', 'danger');
        }
    };

    const activateUser = async (userId) => {
        if (!await confirmAction(`Are you sure you want to activate user ID: ${userId}?`, 'Activate User', 'Activate', 'success')) return;
        try {
            await makeApiRequest(`${API_BASE_URL}/admin/users/${userId}/`, {
                method: 'PATCH',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ is_active: 1 })
            });
            showToast(`User ID: ${userId} activated successfully.`, 'success');
            fetchData('users', state.users.page);
            fetchUserSummary();
        } catch (error) {
            console.error('Error in activateUser:', error);
            showToast(error.message || 'Failed to activate user.', 'danger');
        }
    };

    const resetUserPassword = async (userId) => {
        if (!await confirmAction(`Are you sure you want to reset the password for user ID: ${userId}?`, 'Reset Password', 'Reset', 'warning')) return;
        try {
            await makeApiRequest(`${API_BASE_URL}/admin/user/${userId}/reset-password/`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({})
            });
            showToast(`Password for user ID: ${userId} reset successfully.`, 'success');
            fetchData('users');
        } catch (error) {
            console.error('Error in resetUserPassword:', error);
            showToast(error.message || 'Failed to reset user password.', 'danger');
        }
    };

    const deactivateUser = async (userId) => {
        if (!await confirmAction(`Are you sure you want to deactivate user ID: ${userId}?`, 'Deactivate User', 'Deactivate', 'warning')) return;
        try {
            await makeApiRequest(`${API_BASE_URL}/admin/users/${userId}/`, {
                method: 'PATCH',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ is_active: 0 })
            });
            showToast(`User ID: ${userId} deactivated successfully.`, 'success');
            fetchData('users');
            fetchUserSummary();
        } catch (error) {
            console.error('Error in deactivateUser:', error);
            showToast(error.message || 'Failed to deactivate user.', 'danger');
        }
    };

    const blockUser = async (userId) => {
        if (!await confirmAction(`Are you sure you want to block user ID: ${userId}? This will deactivate their account.`, 'Block User', 'Block', 'danger')) return;
        try {
            await makeApiRequest(`${API_BASE_URL}/admin/users/${userId}/`, {
                method: 'PATCH',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ is_active: 0 })
            });
            showToast(`User ID: ${userId} blocked (deactivated) successfully.`, 'success');
            fetchData('users');
            fetchUserSummary();
        } catch (error) {
            console.error('Error in blockUser:', error);
            showToast(error.message || 'Failed to block user.', 'danger');
        }
    };

    const forceLogoutUser = async (userId) => {
        // Handle call from actionHandlers (DOM element) or Modal (no arg) where ID is in hidden input
        if (userId instanceof HTMLElement) {
            userId = userId.dataset?.id || document.getElementById('overrideUserId')?.value;
        }
        if (!userId) {
            userId = document.getElementById('overrideUserId')?.value;
        }

        if (!userId) {
            showToast('User ID missing.', 'danger');
            return;
        }

        if (!await confirmAction(`Are you sure you want to force logout user ID: ${userId}?`, 'Force Logout', 'Logout', 'danger')) return;
        try {
            await makeApiRequest(`${API_BASE_URL}/admin/user/${userId}/force-logout/`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({})
            });
            showToast(`User ID: ${userId} force logged out successfully.`, 'success');
        } catch (error) {
            console.error('Error in forceLogoutUser:', error);
            showToast(error.message || 'Failed to force logout.', 'danger');
        }
    };

    const handleAdminOverride = async (event) => {
        event.preventDefault();
        const userId = document.getElementById('overrideUserId').value;
        const isActive = document.getElementById('userActiveToggle').checked;

        try {
            await makeApiRequest(`${API_BASE_URL}/admin/users/${userId}/`, {
                method: 'PATCH',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ is_active: isActive ? 1 : 0 })
            });

            showToast('User settings updated successfully.', 'success');
            if (window.bootstrap) {
                const modal = window.bootstrap.Modal.getInstance(document.getElementById('adminOverrideModal'));
                if (modal) modal.hide();
            }
            fetchData('users');
            fetchUserSummary();
        } catch (error) {
            console.error('Error in admin override:', error);
            showToast(error.message || 'Failed to update user settings', 'danger');
        }
    };

    const deleteUser = async (userId) => {
        if (!await confirmAction('Are you sure you want to delete this user?', 'Delete User', 'Delete', 'danger')) return;
        try {
            await makeApiRequest(`${API_BASE_URL}/admin/users/${userId}/`, { method: 'DELETE' });
            showToast('User deleted successfully!', 'success');
            fetchData('users');
            fetchUserSummary();
            fetchPendingUsers();
        } catch (error) {
            console.error('Error in deleteUser:', error);
            showToast(error.message || 'Failed to delete user.', 'danger');
        }
    };

    const fetchUserSummary = async () => {
        try {
            const userSummaryData = await makeApiRequest(`${API_BASE_URL}/admin/users/summary/`);
            document.getElementById('totalUsersCount').textContent = userSummaryData.total_users || '0';
            document.getElementById('activeUsersCount').textContent = userSummaryData.active_users || '0';
            document.getElementById('inactiveUsersCount').textContent = userSummaryData.inactive_users || '0';
            document.getElementById('blockedUsersCount').textContent = userSummaryData.blocked_users || '0';
        } catch (error) {
            console.error('Error in fetchUserSummary:', error);
        }
    };

    const fetchRecentActivity = async () => {
        try {
            const activities = await makeApiRequest(`${API_BASE_URL}/admin/recent-activity/`);
            const recentActivityBody = document.getElementById('recentActivityBody');
            recentActivityBody.innerHTML = '';

            if (activities.length === 0) {
                recentActivityBody.appendChild(createEl('tr', {}, createEl('td', { colspan: 6, class: 'text-center py-4 text-muted', text: 'No recent activity found.' })));
            } else {
                activities.forEach(activity => {
                    const row = createEl('tr');
                    const activityType = activity.type || 'N/A';
                    let badgeClass = 'bg-info';
                    let iconClass = 'bi-info-circle';

                    if (activityType.includes('Created')) {
                        badgeClass = 'bg-success';
                        iconClass = 'bi-person-plus-fill';
                    } else if (activityType.includes('Submitted')) {
                        badgeClass = 'bg-primary';
                        iconClass = 'bi-file-earmark-check-fill';
                    } else if (activityType.includes('Updated')) {
                        badgeClass = 'bg-warning text-dark';
                        iconClass = 'bi-pencil-square';
                    }

                    row.appendChild(createEl('td', { class: 'ps-4' },
                        createEl('div', { class: `badge ${badgeClass} bg-opacity-75` }, createEl('i', { class: `bi ${iconClass}` }))
                    ));
                    row.appendChild(createEl('td', { class: 'small text-muted', text: new Date(activity.timestamp).toLocaleString() }));
                    row.appendChild(createEl('td', { class: 'fw-medium', text: activity.user }));
                    row.appendChild(createEl('td', { class: 'fw-medium', text: activity.type }));
                    row.appendChild(createEl('td', { class: 'small text-muted', text: activity.details }));
                    row.appendChild(createEl('td', { class: 'text-end pe-4' }));

                    recentActivityBody.appendChild(row);
                });
            }
        } catch (error) {
            console.error('Error in fetchRecentActivity:', error);
        }
    };

    // --- STUDENT MANAGEMENT ---

    const renderStudents = () => {
        const studentsTableBody = document.getElementById('studentsTableBody');
        studentsTableBody.innerHTML = '';
        const fragment = document.createDocumentFragment();
        const students = state.students.data;

        if (students.length === 0) {
            studentsTableBody.appendChild(createEl('tr', {},
                createEl('td', { colspan: 9, class: 'text-center py-5 text-muted' },
                    createEl('div', { class: 'd-flex flex-column align-items-center' },
                        createEl('i', { class: 'bi bi-people text-secondary fs-1 mb-2' }),
                        createEl('span', { text: 'No student data found.' })
                    )
                )
            ));
        } else {
            students.forEach(student => {
                const row = createEl('tr', { id: `student-row-${student.student_id}`, class: 'interactive-table-row' });

                row.appendChild(createEl('td', { class: 'mobile-card-select', dataset: { label: 'Select' } }, createEl('input', { type: 'checkbox', class: 'student-checkbox form-check-input', value: student.student_id })));
                row.appendChild(createEl('td', { dataset: { action: 'viewStudentDetails', id: student.student_id, label: 'Student ID' }, style: { cursor: 'pointer' } },
                    createEl('div', {},
                        createEl('span', { class: 'cell-label', text: student.student_id }),
                        createEl('span', { class: 'cell-sub', text: student.school_name || 'School n/a' })
                    )
                ));
                row.appendChild(createEl('td', { dataset: { action: 'viewStudentDetails', id: student.student_id, label: 'Name' }, style: { cursor: 'pointer' } },
                    createEl('div', {},
                        createEl('span', { class: 'cell-label', text: student.name }),
                        createEl('span', { class: 'cell-sub', text: student.gender || '—' })
                    )
                ));
                row.appendChild(createEl('td', { dataset: { action: 'viewStudentDetails', id: student.student_id, label: 'Age' }, style: { cursor: 'pointer' }, text: student.age ?? 'N/A' }));
                row.appendChild(createEl('td', { dataset: { action: 'viewStudentDetails', id: student.student_id, label: 'Gender' }, style: { cursor: 'pointer' }, text: student.gender || 'N/A' }));
                row.appendChild(createEl('td', { dataset: { action: 'viewStudentDetails', id: student.student_id, label: 'School' }, style: { cursor: 'pointer' } },
                    createEl('span', { class: 'cell-label', text: student.school_name || 'N/A' })
                ));
                row.appendChild(createEl('td', { class: 'd-none d-lg-table-cell', dataset: { label: 'Status' } }, createEl('span', { class: `badge ${getStatusBadgeClass(student.status)}`, text: student.status || 'Active' })));
                row.appendChild(createEl('td', { class: 'd-none d-sm-table-cell text-muted', dataset: { label: 'Last Visit' } }, createEl('div', {},
                    createEl('span', { class: 'cell-label', text: student.last_visit ? formatDate(student.last_visit) : 'N/A' }),
                    createEl('span', { class: 'cell-sub', text: student.last_visit ? 'Last visit' : '' })
                )));

                row.appendChild(createEl('td', { class: 'text-end pe-4 mobile-card-actions', dataset: { label: 'Actions' } },
                    createEl('div', { class: 'd-none d-md-flex justify-content-end gap-2' },
                        createEl('button', { class: 'btn btn-link p-1 action-btn text-blue', dataset: { action: 'exportSingleStudent', id: student.student_id }, 'aria-label': 'Export data', html: '<i class="bi bi-download"></i>' }),
                        createEl('button', { class: 'btn btn-link p-1 action-btn', dataset: { action: 'editStudent', id: student.student_id }, 'aria-label': 'Edit student', html: '<i class="bi bi-pencil"></i>' }),
                        createEl('button', { class: 'btn btn-link p-1 action-btn delete text-danger', dataset: { action: 'deleteStudent', id: student.student_id }, 'aria-label': 'Delete student', html: '<i class="bi bi-trash"></i>' })
                    )
                ));

                fragment.appendChild(row);
            });
            studentsTableBody.appendChild(fragment);
        }

        const page = state.students.page;
        const count = state.students.count;
        const pageSize = state.students.pageSize;

        document.getElementById('patientPaginationInfo').textContent =
            `Showing ${count > 0 ? (page - 1) * pageSize + 1 : 0}-${Math.min(page * pageSize, count)} of ${count} entries`;
        document.getElementById('patientPrevBtn').disabled = !state.students.previous;
        document.getElementById('patientNextBtn').disabled = !state.students.next;
    };

    document.getElementById('genderFilter').addEventListener('change', function () {
        state.students.gender = this.value;
        fetchData('students', 1);
    });

    document.getElementById('statusFilter').addEventListener('change', function () {
        state.students.status = this.value;
        fetchData('students', 1);
    });

    const clearPatientFilters = () => {
        document.getElementById('patientSearchInput').value = '';
        document.getElementById('genderFilter').value = '';
        document.getElementById('statusFilter').value = '';
        document.getElementById('dateFromFilter').value = '';
        document.getElementById('dateToFilter').value = '';
        state.students.q = '';
        state.students.gender = '';
        state.students.status = '';
        state.students.from_date = '';
        state.students.to_date = '';
        fetchData('students', 1);
    };

    const applyPatientFilters = () => {
        state.students.from_date = document.getElementById('dateFromFilter').value;
        state.students.to_date = document.getElementById('dateToFilter').value;
        fetchData('students', 1);
    };

    const showFlaggedStudents = () => {
        document.getElementById('statusFilter').value = CONSTANTS.STATUS.FLAGGED;
        state.students.status = CONSTANTS.STATUS.FLAGGED;
        fetchData('students', 1);
    };

    const showLockedStudents = () => {
        document.getElementById('statusFilter').value = CONSTANTS.STATUS.LOCKED;
        state.students.status = CONSTANTS.STATUS.LOCKED;
        fetchData('students', 1);
    };

    const editStudent = async (studentId) => {
        try {
            // Fetch student data first
            const data = await makeApiRequest(`${API_BASE_URL}/admin/student/${studentId}/`);

            // Populate Modal Fields
            document.getElementById('editStudentId').value = data.student_id;
            document.getElementById('editName').value = data.name;
            document.getElementById('editAge').value = data.age;
            document.getElementById('editGender').value = data.gender;
            document.getElementById('editStatus').value = data.status || CONSTANTS.STATUS.ACTIVE;
            document.getElementById('editSchool').value = data.school_name || '';
            document.getElementById('editHeight').value = data.height || '';
            document.getElementById('editWeight').value = data.weight || '';
            document.getElementById('editParentalMyopia').value = data.parental_myopia || '';

            // Reset Clinical Fields to prevent stale data
            const clinicalFields = [
                'edit_ucva_re', 'edit_sphere_re', 'edit_al_re',
                'edit_ucva_le', 'edit_sphere_le', 'edit_al_le',
                'edit_outdoor_time', 'edit_screen_time', 'edit_sleep_duration', 'edit_reading_distance',
                'edit_lighting', 'edit_seating', 'edit_classroom'
            ];
            clinicalFields.forEach(id => {
                const el = document.getElementById(id);
                if (el) el.value = '';
            });

            // Populate Clinical Data (Baseline) if available
            if (data.baseline) {
                const b = data.baseline;
                // Ocular
                if (b.ocular) {
                    document.getElementById('edit_ucva_re').value = b.ocular.uncorrectedvisual_acuity_right_eye || '';
                    document.getElementById('edit_sphere_re').value = b.ocular.spherical_power_right_eye || '';
                    document.getElementById('edit_al_re').value = b.ocular.axial_length_right_eye || '';
                    document.getElementById('edit_ucva_le').value = b.ocular.uncorrectedvisual_acuity_left_eye || '';
                    document.getElementById('edit_sphere_le').value = b.ocular.spherical_power_left_eye || '';
                    document.getElementById('edit_al_le').value = b.ocular.axial_length_left_eye || '';
                }
                // Lifestyle
                if (b.lifestyle) {
                    document.getElementById('edit_outdoor_time').value = b.lifestyle.outdoor_time || '';
                    document.getElementById('edit_screen_time').value = b.lifestyle.screen_time || '';
                    document.getElementById('edit_sleep_duration').value = b.lifestyle.sleep_duration || '';
                    document.getElementById('edit_reading_distance').value = b.lifestyle.reading_distance || '';
                }
                // Environment
                if (b.environment) {
                    document.getElementById('edit_lighting').value = b.environment.lighting || '';
                    document.getElementById('edit_seating').value = b.environment.seating_position || '';
                    document.getElementById('edit_classroom').value = b.environment.classroom_strength || '';
                }
            }

            if (window.bootstrap) {
                const modalEl = document.getElementById('editStudentModal');
                const modal = window.bootstrap.Modal.getOrCreateInstance(modalEl);
                modal.show();
            }
        } catch (error) {
            console.error('Error fetching student for edit:', error);
            showToast('Failed to load student data.', 'danger');
        }
    };

    const saveStudentEdits = async () => {
        const studentId = document.getElementById('editStudentId').value;
        const parseNum = (val) => (val === '' || val === null) ? null : parseFloat(val);
        const parseStr = (val) => {
            if (val === null || val === undefined) return null;
            const trimmed = String(val).trim();
            return trimmed === '' ? null : trimmed;
        };

        const payload = {
            name: document.getElementById('editName').value,
            age: document.getElementById('editAge').value,
            gender: document.getElementById('editGender').value,
            school_name: document.getElementById('editSchool').value,
            status: document.getElementById('editStatus').value,
            height: parseNum(document.getElementById('editHeight').value),
            weight: parseNum(document.getElementById('editWeight').value),
            parental_myopia: parseStr(document.getElementById('editParentalMyopia').value),

            // Nested Clinical Data
            ocular: {
                uncorrectedvisual_acuity_right_eye: parseStr(document.getElementById('edit_ucva_re').value),
                spherical_power_right_eye: parseStr(document.getElementById('edit_sphere_re').value),
                axial_length_right_eye: parseStr(document.getElementById('edit_al_re').value),
                uncorrectedvisual_acuity_left_eye: parseStr(document.getElementById('edit_ucva_le').value),
                spherical_power_left_eye: parseStr(document.getElementById('edit_sphere_le').value),
                axial_length_left_eye: parseStr(document.getElementById('edit_al_le').value)
            },
            lifestyle: {
                outdoor_time: parseStr(document.getElementById('edit_outdoor_time').value),
                screen_time: parseStr(document.getElementById('edit_screen_time').value),
                sleep_duration: parseStr(document.getElementById('edit_sleep_duration').value),
                reading_distance: parseStr(document.getElementById('edit_reading_distance').value)
            },
            environment: {
                lighting: parseStr(document.getElementById('edit_lighting').value),
                seating_position: parseStr(document.getElementById('edit_seating').value),
                classroom_strength: parseStr(document.getElementById('edit_classroom').value)
            }
        };

        try {
            await makeApiRequest(`${API_BASE_URL}/admin/student/${studentId}/`, {
                method: 'PUT',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify(payload)
            });

            showToast('Student updated successfully.', 'success');

            // Close modal
            if (window.bootstrap) {
                const modalEl = document.getElementById('editStudentModal');
                const modal = window.bootstrap.Modal.getInstance(modalEl);
                if (modal) modal.hide();
            }

            // Refresh list
            fetchData('students', state.students.page);
        } catch (error) {
            console.error('Error saving student:', error);
            showToast('Failed to update student.', 'danger');
        }
    };


    const deleteStudent = (studentId) => {
        const student = state.students.data.find(s => s.student_id === studentId);
        const displayName = student ? student.name : studentId;

        const nameEl = document.getElementById('deleteStudentName');
        if (nameEl) nameEl.textContent = displayName;

        const idInput = document.getElementById('deleteStudentId');
        if (idInput) idInput.value = studentId;

        const modalEl = document.getElementById('deleteStudentModal');
        if (modalEl && window.bootstrap) {
            let modal = window.bootstrap.Modal.getOrCreateInstance(modalEl);
            modal.show();
        } else {
            if (confirm(`Are you sure you want to delete ${displayName}?`)) {
                confirmDeleteStudent();
            }
        }
    };

    const confirmDeleteStudent = async () => {
        const studentId = document.getElementById('deleteStudentId').value;
        if (!studentId) return;

        try {
            await makeApiRequest(`${API_BASE_URL}/admin/student/${studentId}/`, { method: 'DELETE' });
            showToast(`Student ${studentId} deleted successfully.`, 'success');

            if (window.bootstrap) {
                const modalEl = document.getElementById('deleteStudentModal');
                const modal = window.bootstrap.Modal.getInstance(modalEl);
                if (modal) modal.hide();
            }

            fetchData('students', state.students.page);
        } catch (error) {
            console.error('Error in deleteStudent:', error);
            showToast('Failed to delete student.', 'danger');
        }
    };

    // --- FORMS MANAGEMENT ---

    const renderForms = () => {
        const formsDataBody = document.getElementById('formsTableBody');
        if (!formsDataBody) return;
        formsDataBody.innerHTML = '';
        const fragment = document.createDocumentFragment();
        const formsEmptyState = document.getElementById('formsEmptyState');
        const forms = state.forms.data;

        if (forms.length === 0) {
            if (formsEmptyState) formsEmptyState.style.display = 'block';
        } else {
            if (formsEmptyState) formsEmptyState.style.display = 'none';
            forms.forEach(form => {
                const row = createEl('tr', { id: `form-row-${form.id}` });

                const badgeClass = getStatusBadgeClass(form.status);

                row.appendChild(createEl('td', { class: 'ps-4 mobile-card-select', dataset: { label: 'Select' } },
                    createEl('div', { class: 'form-check' }, createEl('input', { class: 'form-check-input forms-checkbox', type: 'checkbox', value: form.id }))
                ));
                row.appendChild(createEl('td', { dataset: { action: 'viewStudentDetails', id: form.student_id, label: 'Student' }, style: { cursor: 'pointer' } },
                    createEl('div', {},
                        createEl('span', { class: 'cell-label', text: form.student_name || 'N/A' }),
                        createEl('span', { class: 'cell-sub', text: form.school_name || 'School n/a' })
                    )
                ));
                row.appendChild(createEl('td', { dataset: { label: 'Form ID' } }, createEl('span', { class: 'text-muted', text: `#${form.id}` })));
                row.appendChild(createEl('td', { dataset: { label: 'School' } }, createEl('span', { class: 'cell-label', text: form.school_name || 'N/A' })));
                row.appendChild(createEl('td', { dataset: { label: 'Status' } }, createEl('span', { class: `badge ${badgeClass}`, text: form.status })));
                row.appendChild(createEl('td', { class: 'text-muted', dataset: { label: 'Submitted' } }, createEl('div', {},
                    createEl('span', { class: 'cell-label', text: formatDate(form.date_submitted) }),
                    createEl('span', { class: 'cell-sub', text: form.submitted_by_username || form.user || '' })
                )));

                const dropdown = createEl('div', { class: 'dropdown' },
                    createEl('button', { class: 'btn btn-sm btn-icon btn-light', type: 'button', dataset: { bsToggle: 'dropdown' }, html: '<i class="bi bi-three-dots-vertical"></i>' }),
                    createEl('ul', { class: 'dropdown-menu dropdown-menu-end' },
                        createEl('li', {}, createEl('a', { class: 'dropdown-item', href: '#', dataset: { action: 'viewFormDetails', id: form.id }, html: '<i class="bi bi-eye me-2"></i>View Details' })),
                        createEl('li', {}, createEl('a', { class: 'dropdown-item text-danger', href: '#', dataset: { action: 'deleteForm', id: form.id }, html: '<i class="bi bi-trash me-2"></i>Delete' }))
                    )
                );
                row.appendChild(createEl('td', { class: 'text-end pe-4 mobile-card-actions', dataset: { label: 'Actions' } }, dropdown));

                fragment.appendChild(row);
            });
            formsDataBody.appendChild(fragment);
        }

        const page = state.forms.page;
        const count = state.forms.count;
        const pageSize = state.forms.pageSize;

        document.getElementById('formsPaginationInfo').textContent =
            `Showing ${count > 0 ? (page - 1) * pageSize + 1 : 0}-${Math.min(page * pageSize, count)} of ${count} forms`;
        document.getElementById('formsPrevBtn').disabled = !state.forms.previous;
        document.getElementById('formsNextBtn').disabled = !state.forms.next;
    };

    document.getElementById('formsSearchInput').addEventListener('input', debounce(function (e) {
        state.forms.q = e.target.value;
        fetchData('forms', 1);
    }, 300));

    const applyFormsFilters = () => {
        state.forms.status = document.getElementById('formsStatusFilter').value;
        state.forms.user = document.getElementById('formsUserFilter').value;
        state.forms.from_date = document.getElementById('formsDateFrom').value;
        state.forms.to_date = document.getElementById('formsDateTo').value;
        fetchData('forms', 1);
    };

    const clearFormsFilters = () => {
        document.getElementById('formsSearchInput').value = '';
        document.getElementById('formsStatusFilter').value = '';
        document.getElementById('formsUserFilter').value = '';
        document.getElementById('formsDateFrom').value = '';
        document.getElementById('formsDateTo').value = '';

        state.forms.q = '';
        state.forms.status = '';
        state.forms.user = '';
        state.forms.from_date = '';
        state.forms.to_date = '';
        fetchData('forms', 1);
    };

    // --- FOLLOW-UP MANAGEMENT ---

    const renderFollowups = () => {
        const followupsTableBody = document.getElementById('followupsTableBody');
        followupsTableBody.innerHTML = '';
        followupsTableBody.className = ''; // Remove data-list class to maintain table layout
        const fragment = document.createDocumentFragment();
        const followups = state.followups.data;

        if (followups.length === 0) {
            followupsTableBody.appendChild(createEl('tr', {},
                createEl('td', { colspan: 7, class: 'text-center py-5 text-muted' },
                    createEl('div', { class: 'd-flex flex-column align-items-center' },
                        createEl('i', { class: 'bi bi-calendar-x text-secondary fs-1 mb-2' }),
                        createEl('span', { text: 'No follow-up data found.' })
                    )
                )
            ));
        } else {
            followups.forEach(followup => {
                const row = createEl('tr', { id: `followup-row-${followup.id}` });

                row.appendChild(createEl('td', { class: 'ps-4' },
                    createEl('div', { class: 'form-check' }, createEl('input', { class: 'form-check-input followup-checkbox', type: 'checkbox', value: followup.id }))
                ));
                row.appendChild(createEl('td', { dataset: { action: 'viewStudentDetails', id: followup.student_id }, style: { cursor: 'pointer' } },
                    createEl('div', {},
                        createEl('span', { class: 'cell-label', text: followup.student_name || 'N/A' }),
                        createEl('span', { class: 'cell-sub', text: followup.school_name || 'School n/a' })
                    )
                ));
                row.appendChild(createEl('td', {}, createEl('span', { class: 'text-muted', text: `#${followup.id}` })));
                row.appendChild(createEl('td', {}, createEl('span', { class: 'cell-label', text: followup.school_name || 'N/A' })));
                row.appendChild(createEl('td', {}, createEl('span', { class: `badge ${getStatusBadgeClass(followup.status)}`, text: followup.status || CONSTANTS.STATUS.SCHEDULED })));
                row.appendChild(createEl('td', { class: 'text-muted' }, createEl('div', {},
                    createEl('span', { class: 'cell-label', text: formatDate(followup.last_visit_date) }),
                    createEl('span', { class: 'cell-sub', text: followup.clinician || '' })
                )));

                const dropdown = createEl('div', { class: 'dropdown' },
                    createEl('button', { class: 'btn btn-sm btn-icon btn-light', type: 'button', dataset: { bsToggle: 'dropdown' }, 'aria-label': 'Actions', html: '<i class="bi bi-three-dots-vertical"></i>' }),
                    createEl('ul', { class: 'dropdown-menu dropdown-menu-end' },
                        createEl('li', {}, createEl('a', { class: 'dropdown-item', href: '#', dataset: { action: 'viewFollowupDetails', id: followup.id }, html: '<i class="bi bi-eye me-2"></i>View Details' })),
                        createEl('li', {}, createEl('a', { class: 'dropdown-item text-danger', href: '#', dataset: { action: 'deleteFollowup', id: followup.id }, html: '<i class="bi bi-trash me-2"></i>Delete Follow-up' }))
                    )
                );
                row.appendChild(createEl('td', { class: 'text-end pe-4' }, dropdown));

                fragment.appendChild(row);
            });
            followupsTableBody.appendChild(fragment);
        }

        const page = state.followups.page;
        const count = state.followups.count;
        const pageSize = state.followups.pageSize;

        document.getElementById('followupPaginationInfo').textContent =
            `Showing ${count > 0 ? (page - 1) * pageSize + 1 : 0}-${Math.min(page * pageSize, count)} of ${count} follow-ups`;
        document.getElementById('followupPrevBtn').disabled = !state.followups.previous;
        document.getElementById('followupNextBtn').disabled = !state.followups.next;
    };

    const applyFollowupFilters = () => {
        state.followups.q = document.getElementById('followupSearchInput').value;
        state.followups.clinician = document.getElementById('followupClinicianFilter').value;
        fetchData('followups', 1);
    };

    const viewFollowupDetails = async (followupId) => {
        try {
            const data = await makeApiRequest(`${API_BASE_URL}/admin/followups/${followupId}/`);

            const popup = document.getElementById('popupInline');
            const contentDiv = document.getElementById('reviewContent');

            contentDiv.innerHTML = '';
            if (window.renderFullVisitOverlay) {
                const content = window.renderFullVisitOverlay(data);
                if (content instanceof Node) {
                    contentDiv.appendChild(content);
                } else {
                    contentDiv.innerHTML = content || '';
                }
            } else {
                contentDiv.textContent = 'Error loading view.';
            }

            // Hide confirmation buttons (admin context)
            const footerBtns = popup.querySelectorAll('.review-footer .btn-outline-secondary, .review-footer .btn-success');
            footerBtns.forEach(b => b.style.display = 'none');

            popup.style.display = 'flex';
        } catch (error) {
            console.error("Error viewing follow-up details:", error);
            showToast("Failed to load follow-up details.", "danger");
        }
    };

    const viewFormDetails = async (formId) => {
        try {
            const data = await makeApiRequest(`${API_BASE_URL}/admin/forms/${formId}/`);

            const popup = document.getElementById('popupInline');
            const contentDiv = document.getElementById('reviewContent');

            contentDiv.innerHTML = '';
            if (window.renderFullVisitOverlay) {
                const content = window.renderFullVisitOverlay(data);
                if (content instanceof Node) {
                    contentDiv.appendChild(content);
                } else {
                    contentDiv.innerHTML = content || '';
                }
            } else {
                contentDiv.textContent = 'Error loading view.';
            }

            const footerBtns = popup.querySelectorAll('.review-footer .btn-outline-secondary, .review-footer .btn-success');
            footerBtns.forEach(b => b.style.display = 'none');

            popup.style.display = 'flex';
        } catch (error) {
            console.error("Error viewing form details:", error);
            showToast("Failed to load form details.", "danger");
        }
    };

    const deleteFollowup = async (followupId) => {
        if (!await confirmAction(`Are you sure you want to delete follow-up ${followupId}?`, 'Delete Follow-up', 'Delete', 'danger')) return;
        try {
            await makeApiRequest(`${API_BASE_URL}/admin/followups/${followupId}/`, { method: 'DELETE' });
            showToast(`Follow-up ${followupId} deleted successfully.`, 'success');
            fetchData('followups', state.followups.page);
        } catch (error) {
            console.error('Error in deleteFollowup:', error);
            showToast(error.message || 'Failed to delete follow-up.', 'danger');
        }
    };


    const deleteForm = async (formId) => {
        if (!await confirmAction(`Are you sure you want to delete form ${formId}?`, 'Delete Form', 'Delete', 'danger')) return;
        try {
            await makeApiRequest(`${API_BASE_URL}/admin/forms/${formId}/`, { method: 'DELETE' });
            showToast(`Form ${formId} deleted successfully.`, 'success');
            fetchData('forms', state.forms.page);
        } catch (error) {
            console.error('Error in deleteForm:', error);
            showToast(error.message || 'Failed to delete form.', 'danger');
        }
    };

    // --- UI INTERACTIONS (Sidebar, Logout) ---

    const handleLogout = () => {
        confirmAction('Are you sure you want to logout?', 'Logout', 'Logout', 'danger').then(async (confirmed) => {
            if (!confirmed) return;

            showToast('Logging out...', 'info');
            setTimeout(async () => {
                await window.Auth.logoutUser({ redirectTo: '/login/' });
            }, 300);
        });
    };

    const logoutBtn = document.getElementById('logout-button');
    if (logoutBtn) {
        logoutBtn.addEventListener('click', (e) => {
            e.preventDefault();
            handleLogout();
        });
    }

    const logoutLink = document.getElementById('logout-link');
    if (logoutLink) {
        logoutLink.addEventListener('click', (e) => {
            e.preventDefault();
            handleLogout();
        });
    }

    // --- BULK ACTIONS ---
    const getSelectedIds = (checkboxClass) => {
        const checkboxes = document.querySelectorAll(`.${checkboxClass}:checked`);
        return Array.from(checkboxes).map(cb => cb.value);
    };

    const performBulkUpdate = async (ids, updateFn, entityName) => {
        if (ids.length === 0) {
            showToast(`Please select at least one ${entityName} to perform this action.`, 'warning');
            return;
        }

        if (!await confirmAction(`Are you sure you want to apply this action to 
            ${ids.length} ${entityName}(s)?`, 'Confirm Action')) {
            return;
        }

        let successCount = 0;
        let failCount = 0;
        showToast('Processing bulk action...', 'info');

        // Process in batches to avoid overwhelming the server/browser
        const BATCH_SIZE = 5;
        for (let i = 0; i < ids.length; i += BATCH_SIZE) {
            const batch = ids.slice(i, i + BATCH_SIZE);
            const promises = batch.map(async (id) => {
                try {
                    await updateFn(id);
                    return true;
                } catch (error) {
                    console.error(`Failed to update ${entityName} ${id}:`, error);
                    return false;
                }
            });

            const results = await Promise.all(promises);
            successCount += results.filter(r => r === true).length;
            failCount += results.filter(r => r === false).length;
        }

        if (successCount > 0) showToast(`Successfully processed ${successCount} ${entityName}s.`, 'success');
        if (failCount > 0) showToast(`Failed to process ${failCount} ${entityName}s.`, 'warning');
    };

    const resetBulkActionUI = (containerId, selectAllId) => {
        const container = document.getElementById(containerId);
        if (container) {
            container.classList.add('d-none');
            container.classList.remove('d-flex');
            container.style.display = '';
        }
        const selectAll = document.getElementById(selectAllId);
        if (selectAll) selectAll.checked = false;
    };

    // Users Bulk Actions
    const bulkActivateUsers = async () => {
        await performBulkUpdate(getSelectedIds('user-checkbox'), async (id) => {
            await makeApiRequest(`${API_BASE_URL}/admin/users/${id}/`, {
                method: 'PATCH',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ is_active: 1 })
            });
        }, 'user');
        fetchData('users');
        resetBulkActionUI('userBulkActions', 'selectAllUsers');
    };

    const bulkDeactivateUsers = async () => {
        await performBulkUpdate(getSelectedIds('user-checkbox'), async (id) => {
            await makeApiRequest(`${API_BASE_URL}/admin/users/${id}/`, {
                method: 'PATCH',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ is_active: 0 })
            });
        }, 'user');
        fetchData('users');
        resetBulkActionUI('userBulkActions', 'selectAllUsers');
    };

    const bulkBlockSelected = async () => {
        await performBulkUpdate(getSelectedIds('user-checkbox'), async (id) => {
            await makeApiRequest(`${API_BASE_URL}/admin/users/${id}/`, {
                method: 'PATCH',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ is_active: 0 })
            });
        }, 'user');
        fetchData('users');
        resetBulkActionUI('userBulkActions', 'selectAllUsers');
    };

    const bulkForceLogout = async () => {
        await performBulkUpdate(getSelectedIds('user-checkbox'), async (id) => {
            await makeApiRequest(`${API_BASE_URL}/admin/user/${id}/force-logout/`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({})
            });
        }, 'user');
    };

    // Student Bulk Actions
    const bulkLockStudents = async () => {
        await performBulkUpdate(getSelectedIds('student-checkbox'), async (id) => {
            await makeApiRequest(`${API_BASE_URL}/admin/student/${id}/`, {
                method: 'PUT',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ status: CONSTANTS.STATUS.LOCKED })
            });
        }, 'student');
        fetchData('students', state.students.page);
        resetBulkActionUI('studentBulkActions', 'selectAllStudents');
    };

    const bulkFlagStudents = async () => {
        await performBulkUpdate(getSelectedIds('student-checkbox'), async (id) => {
            await makeApiRequest(`${API_BASE_URL}/admin/student/${id}/`, {
                method: 'PUT',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ status: CONSTANTS.STATUS.FLAGGED })
            });
        }, 'student');
        fetchData('students', state.students.page);
        resetBulkActionUI('studentBulkActions', 'selectAllStudents');
    };

    const bulkDeleteStudents = async () => {
        await performBulkUpdate(getSelectedIds('student-checkbox'), async (id) => {
            await makeApiRequest(`${API_BASE_URL}/admin/student/${id}/`, { method: 'DELETE' });
        }, 'student');
        fetchData('students', state.students.page);
        resetBulkActionUI('studentBulkActions', 'selectAllStudents');
    };

    const exportSingleStudent = async (studentId) => {
        try {
            showToast(`Preparing export for student ${studentId}...`, 'info');
            await downloadFile(`${API_BASE_URL}/admin/export/student/${encodeURIComponent(studentId)}/`, `Student_Data_${studentId}.xlsx`, { method: 'GET' });
            showToast('Export successful.', 'success');
        } catch (error) {
            console.error('Export Error:', error);
            showToast('Failed to export data.', 'danger');
        }
    };

    const openImportModal = () => {
        if (window.bootstrap) {
            const modal = window.bootstrap.Modal.getOrCreateInstance(document.getElementById('importStudentModal'));
            modal.show();
        }
    };

    const resetImportPreview = () => {
        document.getElementById('importPreviewContainer').classList.add('d-none');
        document.getElementById('btnPreviewImport').classList.remove('d-none');
        const commitBtn = document.getElementById('btnCommitImport');
        commitBtn.classList.add('d-none');
        commitBtn.disabled = false;
        const alertBox = document.getElementById('importAlertBox');
        if (alertBox) alertBox.classList.add('d-none');
        const badges = document.getElementById('importSummaryBadges');
        if (badges) badges.innerHTML = '';
    };

    const handleImportPreview = async (event) => {
        event.preventDefault();
        const form = document.getElementById('importStudentForm');
        const formData = new FormData(form);
        formData.append('preview', 'true');

        const btn = document.getElementById('btnPreviewImport');
        const originalText = btn.innerHTML;
        btn.disabled = true;
        btn.innerHTML = '<span class="spinner-border spinner-border-sm me-2"></span>Validating...';

        try {
            const data = await makeApiRequest(`${API_BASE_URL}/admin/import/students/`, {
                method: 'POST',
                body: formData
            });

            // 1. Render Summary Badges
            const summary = data.summary || {};
            const badgesContainer = document.getElementById('importSummaryBadges');
            badgesContainer.innerHTML = `
                <span class="badge bg-success"><i class="bi bi-plus-circle me-1"></i>${summary.new_count || 0} New</span>
                <span class="badge bg-warning text-dark"><i class="bi bi-arrow-repeat me-1"></i>${summary.update_count || 0} Updates</span>
                <span class="badge ${summary.error_count > 0 ? 'bg-danger' : 'bg-secondary'}">
                    <i class="bi bi-exclamation-triangle me-1"></i>${summary.error_count || 0} Errors
                </span>
            `;

            // 2. Alert Banner & Commit Button State
            const alertBox = document.getElementById('importAlertBox');
            const commitBtn = document.getElementById('btnCommitImport');

            if (summary.error_count > 0) {
                alertBox.className = 'alert alert-danger py-2 small mb-2';
                alertBox.innerHTML = `
                    <i class="bi bi-x-circle-fill me-2"></i>
                    <strong>Cannot import:</strong> Found <strong>${summary.error_count}</strong> row(s) with errors (highlighted in red). 
                    Please fix the spreadsheet file and re-upload before confirming.
                `;
                alertBox.classList.remove('d-none');
                commitBtn.disabled = true;
            } else {
                alertBox.className = 'alert alert-success py-2 small mb-2';
                alertBox.innerHTML = `
                    <i class="bi bi-check-circle-fill me-2"></i>
                    <strong>Validation passed:</strong> All ${summary.total_rows} row(s) are valid. Review the preview below and click <strong>Confirm & Import</strong>.
                `;
                alertBox.classList.remove('d-none');
                commitBtn.disabled = false;
            }

            // 3. Render Preview Table with Color Coding
            const tableHead = document.querySelector('#importPreviewTable thead');
            const tableBody = document.querySelector('#importPreviewTable tbody');

            // Header columns: Status + File headers
            tableHead.innerHTML = `
                <tr>
                    <th style="min-width: 100px;">Status</th>
                    ${data.headers.map(h => `<th>${escapeHtml(h)}</th>`).join('')}
                </tr>
            `;

            tableBody.innerHTML = data.data.map(row => {
                const status = row.__status || 'create';
                const errors = row.__errors || [];

                let rowClass = '';
                let statusBadge = '';

                if (status === 'error') {
                    rowClass = 'table-danger';
                    statusBadge = `
                        <span class="badge bg-danger">Error</span>
                        <div class="small text-danger fw-bold mt-1">${errors.map(e => escapeHtml(e)).join('<br>')}</div>
                    `;
                } else if (status === 'update') {
                    rowClass = 'table-warning';
                    statusBadge = `<span class="badge bg-warning text-dark"><i class="bi bi-arrow-repeat me-1"></i>Update</span>`;
                } else {
                    rowClass = 'table-success';
                    statusBadge = `<span class="badge bg-success"><i class="bi bi-plus-circle me-1"></i>New</span>`;
                }

                return `
                    <tr class="${rowClass}">
                        <td>${statusBadge}</td>
                        ${data.headers.map(h => `<td>${escapeHtml(String(row[h] !== undefined ? row[h] : ''))}</td>`).join('')}
                    </tr>
                `;
            }).join('');

            document.getElementById('importTotalRows').textContent =
                `Displaying preview of ${data.data.length} of ${summary.total_rows} total rows.`;
            document.getElementById('importPreviewContainer').classList.remove('d-none');

            // Switch to Confirm button
            btn.classList.add('d-none');
            commitBtn.classList.remove('d-none');

        } catch (error) {
            console.error('Preview error:', error);
            showToast(error.message, 'danger');
        } finally {
            btn.disabled = false;
            btn.innerHTML = originalText;
        }
    };

    const handleImportCommit = async () => {
        const form = document.getElementById('importStudentForm');
        const formData = new FormData(form);
        // No preview flag = commit

        const btn = document.getElementById('btnCommitImport');
        const originalText = btn.innerHTML;
        btn.disabled = true;
        btn.innerHTML = '<span class="spinner-border spinner-border-sm me-2"></span>Importing...';

        try {
            const data = await makeApiRequest(`${API_BASE_URL}/admin/import/students/`, {
                method: 'POST',
                body: formData
            });

            showToast(data.message, 'success');
            if (window.bootstrap) {
                const modal = window.bootstrap.Modal.getInstance(document.getElementById('importStudentModal'));
                if (modal) modal.hide();
            }
            form.reset();
            resetImportPreview();
            fetchData('students', 1); // Refresh list
        } catch (error) {
            console.error('Import error:', error);
            showToast(error.message, 'danger');
        } finally {
            btn.disabled = false;
            btn.innerHTML = originalText;
        }
    };

    const bulkExportStudents = async () => {
        const ids = getSelectedIds('student-checkbox');

        if (ids.length === 0) {
            if (confirm("No students selected. Do you want to export ALL data?")) {
                await downloadCleanDataset();
            }
            return;
        }

        try {
            showToast(`Preparing export for ${ids.length} selected students...`, 'info');
            await downloadFile(`${API_BASE_URL}/admin/export/excel/`, 'Study_Selected_Data.xlsx', {
                method: 'POST',
                body: JSON.stringify({ student_ids: ids })
            });
            showToast('Export successful.', 'success');
        } catch (error) {
            console.error('Export Error:', error);
            showToast('Failed to export data.', 'danger');
        }
    };

    // --- FORM BUILDER LOGIC ---

    const openFormBuilder = () => {
        document.getElementById('formsListState').style.display = 'none';
        document.getElementById('formBuilderState').style.display = 'block';
        fetchFormQuestions();
    };

    const closeFormBuilder = () => {
        document.getElementById('formBuilderState').style.display = 'none';
        document.getElementById('formsListState').style.display = 'block';
    };

    const fetchFormQuestions = async () => {
        try {
            const response = await makeApiRequest(`${API_BASE_URL}/admin/form-questions/`);
            const questions = response.results || (Array.isArray(response) ? response : []);
            renderFormBuilderQuestions(questions);
        } catch (error) {
            console.error("Error fetching questions:", error);
            showToast("Failed to load questions.", "danger");
        }
    };

    const renderFormBuilderQuestions = (questions) => {
        const container = document.getElementById('questionsListContainer');
        container.innerHTML = '';

        // Group by Section
        const sections = {
            'A': 'Demographics', 'B': 'Lifestyle', 'C': 'Environment',
            'D': 'History', 'E': 'Awareness', 'F': 'Ocular'
        };

        const grouped = questions.reduce((acc, q) => {
            acc[q.section] = acc[q.section] || [];
            acc[q.section].push(q);
            return acc;
        }, {});

        Object.entries(sections).forEach(([secKey, secName]) => {
            const secQuestions = grouped[secKey] || [];

            const sectionCard = createEl('div', { class: 'card border-0 shadow-sm mb-4' },
                createEl('div', { class: 'card-header bg-light fw-bold text-primary border-bottom-0 py-3', text: `Section ${secKey}: ${secName}` }),
                createEl('div', { class: 'card-body p-0' },
                    createEl('div', { class: 'list-group list-group-flush' },
                        ...(secQuestions.length > 0 ? secQuestions.map(q =>
                            createEl('div', { class: 'list-group-item d-flex justify-content-between align-items-center p-3' },
                                createEl('div', {},
                                    createEl('div', { class: 'fw-medium text-dark', text: q.label }),
                                    createEl('div', { class: 'text-muted small' },
                                        createEl('span', { class: 'badge bg-secondary bg-opacity-10 text-secondary border me-2', text: q.input_type }),
                                        `Order: ${q.order}`
                                    )
                                ),
                                createEl('div', {},
                                    createEl('button', { class: 'btn btn-sm btn-outline-primary border-0 me-1', dataset: { action: 'editFormQuestion', id: q.id }, html: '<i class="bi bi-pencil"></i>' }),
                                    createEl('button', { class: 'btn btn-sm btn-outline-danger border-0', dataset: { action: 'deleteFormQuestion', id: q.id }, html: '<i class="bi bi-trash"></i>' })
                                )
                            )
                        ) : [createEl('div', { class: 'p-3 text-muted small fst-italic', text: 'No custom questions in this section.' })])
                    )
                )
            );
            container.appendChild(sectionCard);
        });
    };

    const previewQuestion = () => {
        const form = document.getElementById('addQuestionForm');
        const label = form.querySelector('[name="label"]').value || 'Question Label';
        const type = form.querySelector('[name="input_type"]').value;
        const container = document.getElementById('questionPreviewContainer');
        const content = document.getElementById('previewContent');

        let inputHtml = '';
        if (type === 'text') {
            inputHtml = `<input type="text" class="form-control" placeholder="Text answer...">`;
        } else if (type === 'number') {
            inputHtml = `<input type="number" class="form-control" placeholder="0">`;
        } else if (type === 'textarea') {
            inputHtml = `<textarea class="form-control" rows="2" placeholder="Long answer..."></textarea>`;
        } else if (type === 'boolean') {
            inputHtml = `
                <div class="d-flex gap-3 pt-2">
                    <div class="form-check"><input class="form-check-input" type="radio" name="preview_bool" id="p_yes"> <label class="form-check-label" for="p_yes">Yes</label></div>
                    <div class="form-check"><input class="form-check-input" type="radio" name="preview_bool" id="p_no"> <label class="form-check-label" for="p_no">No</label></div>
                </div>`;
        }

        // Use escapeHtml from utils.js for safety
        content.innerHTML = `<label class="form-label">${escapeHtml(label)}</label>${inputHtml}`;
        container.style.display = 'block';
    };

    const editFormQuestion = async (id) => {
        try {
            const q = await makeApiRequest(`${API_BASE_URL}/admin/form-questions/${id}/`);
            const form = document.getElementById('addQuestionForm');

            form.querySelector('[name="id"]').value = q.id;
            form.querySelector('[name="section"]').value = q.section;
            form.querySelector('[name="label"]').value = q.label;
            form.querySelector('[name="input_type"]').value = q.input_type;
            form.querySelector('[name="order"]').value = q.order;

            // UI Updates
            document.getElementById('saveQuestionBtn').textContent = 'Update Question';
            document.getElementById('cancelEditBtn').style.display = 'block';

        } catch (error) {
            console.error("Error fetching question details:", error);
            showToast("Failed to load question details.", "danger");
        }
    };

    const resetQuestionForm = () => {
        const form = document.getElementById('addQuestionForm');
        form.reset();
        form.querySelector('[name="id"]').value = '';
        form.querySelector('[name="order"]').value = 0;

        document.getElementById('questionPreviewContainer').style.display = 'none';
        document.getElementById('saveQuestionBtn').textContent = 'Add Question';
        document.getElementById('cancelEditBtn').style.display = 'none';
    };

    const handleCreateQuestion = async (event) => {
        event.preventDefault();
        const form = event.target;
        const formData = new FormData(form);
        const payload = Object.fromEntries(formData.entries());
        const id = payload.id;

        const method = id ? 'PUT' : 'POST';
        const url = id
            ? `${API_BASE_URL}/admin/form-questions/${id}/`
            : `${API_BASE_URL}/admin/form-questions/`;

        try {
            await makeApiRequest(url, {
                method: method,
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify(payload)
            });

            showToast(`Question ${id ? 'updated' : 'added'} successfully.`, 'success');
            resetQuestionForm();
            fetchFormQuestions();
        } catch (error) {
            console.error("Error saving question:", error);
            showToast("Failed to save question.", "danger");
        }
    };

    const deleteFormQuestion = async (id) => {
        if (!await confirmAction("Are you sure you want to delete this question? Existing data for this question will be preserved in JSON but hidden from view.", "Delete Question", "Delete", "danger")) return;

        try {
            await makeApiRequest(`${API_BASE_URL}/admin/form-questions/${id}/`, { method: 'DELETE' });
            showToast('Question deleted.', 'success');
            fetchFormQuestions();
        } catch (error) {
            console.error("Error deleting question:", error);
            showToast("Failed to delete question.", "danger");
        }
    };

    // Forms Bulk Actions
    document.addEventListener('change', (e) => {
        if (e.target.classList.contains('forms-checkbox')) {
            const checkedCount = document.querySelectorAll('.forms-checkbox:checked').length;
            const card = document.getElementById('bulkActionsCard');
            if (card) {
                card.style.display = checkedCount > 0 ? 'block' : 'none';
                if (checkedCount > 0) card.classList.remove('d-none');
            }
            const countLabel = document.getElementById('selectedCount');
            if (countLabel) countLabel.textContent = `${checkedCount} forms selected`;
        }
        if (e.target.id === 'selectAllForms') {
            const isChecked = e.target.checked;
            document.querySelectorAll('.forms-checkbox').forEach(cb => cb.checked = isChecked);
            const firstCb = document.querySelector('.forms-checkbox');
            if (firstCb) firstCb.dispatchEvent(new Event('change', { bubbles: true }));
        }
    });

    const bulkValidateForms = async () => {
        await performBulkUpdate(getSelectedIds('forms-checkbox'), async (id) => {
            await makeApiRequest(`${API_BASE_URL}/admin/forms/${id}/`, {
                method: 'PATCH',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ status: CONSTANTS.STATUS.VALIDATED })
            });
        }, 'form');
        fetchData('forms', state.forms.page);
        resetBulkActionUI('bulkActionsCard', 'selectAllForms');
    };

    const bulkLockForms = async () => {
        await performBulkUpdate(getSelectedIds('forms-checkbox'), async (id) => {
            await makeApiRequest(`${API_BASE_URL}/admin/forms/${id}/`, { // Assuming forms endpoint
                method: 'PATCH',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ status: CONSTANTS.STATUS.LOCKED })
            });
        }, 'form');
        fetchData('forms', state.forms.page);
        resetBulkActionUI('bulkActionsCard', 'selectAllForms');
    };

    const bulkFlagForms = async () => {
        await performBulkUpdate(getSelectedIds('forms-checkbox'), async (id) => {
            await makeApiRequest(`${API_BASE_URL}/admin/forms/${id}/`, {
                method: 'PATCH',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ status: CONSTANTS.STATUS.FLAGGED })
            });
        }, 'form');
        fetchData('forms', state.forms.page);
        resetBulkActionUI('bulkActionsCard', 'selectAllForms');
    };

    // --- EVENT DELEGATION HANDLER ---
    const actionHandlers = {
        // Navigation
        showSection: (el) => showSection(el.dataset.target, el),
        toggleTheme: () => window.toggleTheme(),

        // User Actions
        editUser: (el) => editUser(el.dataset.id),
        deleteUser: (el) => deleteUser(el.dataset.id),
        approveUser: (el) => approveUser(el.dataset.id),
        rejectUser: (el) => rejectUser(el.dataset.id),

        // Student Actions
        viewStudentDetails: (el) => window.viewStudentDetails(el.dataset.id), // Assuming viewStudentDetails is in centralize.js or global
        editStudent: (el) => editStudent(el.dataset.id),
        deleteStudent: (el) => deleteStudent(el.dataset.id),
        exportSingleStudent: (el) => exportSingleStudent(el.dataset.id),

        // Form Actions
        viewFormDetails: (el) => viewFormDetails(el.dataset.id),
        deleteForm: (el) => deleteForm(el.dataset.id),

        // Followup Actions
        viewFollowupDetails: (el) => viewFollowupDetails(el.dataset.id),
        deleteFollowup: (el) => deleteFollowup(el.dataset.id),

        // Bulk Actions
        bulkActivateUsers: bulkActivateUsers,
        bulkDeactivateUsers: bulkDeactivateUsers,
        bulkBlockSelected: bulkBlockSelected,
        bulkForceLogout: bulkForceLogout,
        bulkLockStudents: bulkLockStudents,
        bulkFlagStudents: bulkFlagStudents,
        bulkDeleteStudents: bulkDeleteStudents,
        bulkExportStudents: bulkExportStudents,
        bulkValidateForms: bulkValidateForms,
        bulkLockForms: bulkLockForms,
        bulkFlagForms: bulkFlagForms,

        // Modals & Tools
        openImportModal: openImportModal,
        // openFormBuilder: openFormBuilder, // Form Builder Feature Disabled
        // closeFormBuilder: closeFormBuilder, // Form Builder Feature Disabled
        exportFormsData: exportFormsData, // Trigger modal or direct
        openNewFollowup: () => window.openNewFollowup(),
        openNewClinicalEntry: () => window.openNewClinicalEntry(),

        // Form Builder
        editFormQuestion: (el) => editFormQuestion(el.dataset.id),
        deleteFormQuestion: (el) => deleteFormQuestion(el.dataset.id),
        previewQuestion: previewQuestion,
        resetQuestionForm: resetQuestionForm,

        // Filters
        clearPatientFilters: clearPatientFilters,
        applyPatientFilters: applyPatientFilters,
        showFlaggedStudents: showFlaggedStudents,
        showLockedStudents: showLockedStudents,
        clearFormsFilters: clearFormsFilters,
        applyFormsFilters: applyFormsFilters,
        applyFollowupFilters: applyFollowupFilters,

        // Pagination
        prevUserPage: prevUserPage,
        nextUserPage: nextUserPage,
        prevPatientPage: prevPatientPage,
        nextPatientPage: nextPatientPage,
        prevFollowupPage: prevFollowupPage,
        nextFollowupPage: nextFollowupPage,
        prevFormsPage: prevFormsPage,
        nextFormsPage: nextFormsPage,

        // Misc
        downloadCleanDataset: downloadCleanDataset,
        handleImportCommit: handleImportCommit,
        saveStudentEdits: saveStudentEdits,
        confirmDeleteStudent: confirmDeleteStudent,
        submitProfileUpdate: submitProfileUpdate,
        openEditProfile: openEditProfile,
        openPreferences: openPreferences,
        refreshDashboardNow: () => {
            fetchDashboardSummary();
            fetchRecentActivity();
            fetchPatientQueue();
        },
        forceLogoutUser: forceLogoutUser
    };

    document.addEventListener('click', (e) => {
        const target = e.target.closest('[data-action]');
        if (target) {
            const action = target.dataset.action;
            if (actionHandlers[action]) {
                // Only prevent default if it's a link or button to stop navigation/submit
                if (target.tagName === 'A' || target.tagName === 'BUTTON') {
                    e.preventDefault();
                }
                actionHandlers[action](target);
            }
        }
    });

    // Expose specific functions needed by HTML forms (onsubmit)
    window.handleCreateUser = handleCreateUser;
    window.handleCreateAdmin = handleCreateAdmin;
    window.handleResetPassword = handleResetPassword;
    window.handleAdminOverride = handleAdminOverride;
    window.handleImportPreview = handleImportPreview;
    window.handleCreateQuestion = handleCreateQuestion;
    window.showSection = showSection;
    window.fetchForms = (page) => fetchData('forms', page);
    window.fetchFollowups = (page = 1) => fetchData('followups', page);
    window.fetchStudents = (page = 1) => fetchData('students', page);

    // --- INITIALIZATION ---


    const populateFilterUsers = async () => {
        try {
            const users = await makeApiRequest(`${API_BASE_URL}/admin/users/options/`);
            if (!Array.isArray(users)) return;
            [
                { id: 'followupClinicianFilter', defaultLabel: 'All Clinicians' },
                { id: 'formsUserFilter', defaultLabel: 'All Users' }
            ].forEach(({ id, defaultLabel }) => {
                const selectEl = document.getElementById(id);
                if (!selectEl) return;
                const currentVal = selectEl.value;
                selectEl.innerHTML = `<option value="">${defaultLabel}</option>`;
                users.forEach(u => {
                    const opt = document.createElement('option');
                    opt.value = u.id;
                    opt.textContent = u.name;
                    selectEl.appendChild(opt);
                });
                selectEl.value = currentVal;
            });
        } catch (error) {
            console.warn('Unable to load user filter options:', error);
        }
    };

    function init() {
        showSection(CONSTANTS.SECTIONS.DASHBOARD, document.getElementById('nav-dashboard-link'));
        fetchUserProfile();
        populateFilterUsers();

        const followupClinicianFilter = document.getElementById('followupClinicianFilter');
        if (followupClinicianFilter) {
            followupClinicianFilter.addEventListener('change', applyFollowupFilters);
        }
        const formsUserFilter = document.getElementById('formsUserFilter');
        if (formsUserFilter) {
            formsUserFilter.addEventListener('change', applyFormsFilters);
        }

        // Attach Search Listeners
        const userSearchInput = document.getElementById('userSearchInput');
        if (userSearchInput) {
            userSearchInput.addEventListener('input', debounce(function () {
                state.users.search = userSearchInput.value.trim();
                fetchData('users', 1);
            }, 300));
        }

        const patientSearchInput = document.getElementById('patientSearchInput');
        if (patientSearchInput) {
            patientSearchInput.addEventListener('input', debounce(function () {
                state.students.q = patientSearchInput.value.trim();
                fetchData('students', 1);
            }, 300));
        }

        const followupSearchInput = document.getElementById('followupSearchInput');
        if (followupSearchInput) {
            followupSearchInput.addEventListener('input', debounce(applyFollowupFilters, 300));
        }

        // Import File Reset Listener
        const importFile = document.getElementById('importFile');
        if (importFile) importFile.addEventListener('change', resetImportPreview);

        // User Table Checkbox Logic
        document.addEventListener('change', function (e) {
            if (e.target.id === 'selectAllUsers') {
                const isChecked = e.target.checked;
                document.querySelectorAll('.user-checkbox').forEach(cb => cb.checked = isChecked);
                updateUserBulkActionsUI();
            }
            if (e.target.classList.contains('user-checkbox')) {
                const allChecked = Array.from(document.querySelectorAll('.user-checkbox')).every(cb => cb.checked);
                const selectAll = document.getElementById('selectAllUsers');
                if (selectAll) selectAll.checked = allChecked;
                updateUserBulkActionsUI();
            }

            // Student Table Checkbox Logic
            if (e.target.id === 'selectAllStudents') {
                const isChecked = e.target.checked;
                document.querySelectorAll('.student-checkbox').forEach(cb => cb.checked = isChecked);
                updateStudentBulkActionsUI();
            }
            if (e.target.classList.contains('student-checkbox')) {
                const allChecked = Array.from(document.querySelectorAll('.student-checkbox')).every(cb => cb.checked);
                const selectAll = document.getElementById('selectAllStudents');
                if (selectAll) selectAll.checked = allChecked;
                updateStudentBulkActionsUI();
            }
        });

        const updateStudentBulkActionsUI = () => {
            const count = document.querySelectorAll('.student-checkbox:checked').length;
            const container = document.getElementById('studentBulkActions');
            const countLabel = document.getElementById('studentSelectedCount');
            if (container) {
                if (count > 0) {
                    container.classList.remove('d-none');
                    container.classList.add('d-flex');
                    if (countLabel) countLabel.textContent = `${count} selected`;
                } else {
                    container.classList.add('d-none');
                    container.classList.remove('d-flex');
                }
            }
        };

        const updateUserBulkActionsUI = () => {
            const count = document.querySelectorAll('.user-checkbox:checked').length;
            const container = document.getElementById('userBulkActions');
            const countLabel = document.getElementById('userSelectedCount');
            if (container) {
                if (count > 0) {
                    container.classList.remove('d-none');
                    container.classList.add('d-flex');
                    if (countLabel) countLabel.textContent = `${count} selected`;
                } else {
                    container.classList.add('d-none');
                    container.classList.remove('d-flex');
                }
            }
        };
    }

    // --- ADVANCED QUERY BUILDER LOGIC ---
    const queryBuilderForm = document.getElementById('queryBuilderForm');
    const btnRunQuery = document.getElementById('btnRunQuery');
    const queryResultsBody = document.getElementById('queryResultsBody');
    const queryResultCount = document.getElementById('queryResultCount');
    const btnExportQuery = document.getElementById('btnExportQuery');
    let currentQueryStudentIds = [];
    let currentQueryTruncated = false;

    if (btnRunQuery) {
        btnRunQuery.addEventListener('click', async () => {
            const formData = new FormData(queryBuilderForm);
            const params = new URLSearchParams();
            for (let [key, value] of formData.entries()) {
                if (value) params.append(key, value);
            }
            params.set('page_size', '1000');

            try {
                btnRunQuery.disabled = true;
                btnRunQuery.innerHTML = '<span class="spinner-border spinner-border-sm me-2"></span>Running...';

                const data = await makeApiRequest(`${API_BASE_URL}/admin/query-builder/?${params.toString()}`);

                const results = data.results || data;
                currentQueryTruncated = Boolean(data.next);

                queryResultCount.textContent = data.next
                    ? `${results.length} of ${data.count}`
                    : String(data.count || results.length);

                if (results.length === 0) {
                    queryResultsBody.innerHTML = `<tr><td colspan="5" class="text-center text-muted py-5"><i class="bi bi-inbox fs-3 d-block mb-2"></i>No matching records found.</td></tr>`;
                    btnExportQuery.disabled = true;
                    currentQueryStudentIds = [];
                } else {
                    currentQueryStudentIds = results.map(v => v.student?.student_id || v.student_id);
                    queryResultsBody.innerHTML = results.map(visit => {
                        const student = visit.student || {};
                        return `<tr>
                            <td>${escapeHtml(String(student.student_id || '--'))}</td>
                            <td class="fw-bold text-primary">${escapeHtml(String(student.name || '--'))}</td>
                            <td>${escapeHtml(String(student.age || '--'))}</td>
                            <td>${escapeHtml(String(student.gender || '--'))}</td>
                            <td>${escapeHtml(formatDate(visit.visit_date))}</td>
                        </tr>`;
                    }).join('');
                    btnExportQuery.disabled = false;
                }
            } catch (error) {
                console.error("Query Error:", error);
                showToast("An error occurred", "danger");
            } finally {
                btnRunQuery.disabled = false;
                btnRunQuery.innerHTML = '<i class="bi bi-play-fill me-2"></i>Run Query';
            }
        });
    }

    if (btnExportQuery) {
        btnExportQuery.addEventListener('click', async () => {
            const uniqueStudentIds = [...new Set(currentQueryStudentIds.filter(Boolean))];
            if (uniqueStudentIds.length === 0) return;
            if (currentQueryTruncated) {
                const proceed = await confirmAction(
                    `Query matched more than 1,000 visits. Only ${uniqueStudentIds.length} unique student(s) from the first 1,000 rows will be exported. Continue?`,
                    'Partial Query Export'
                )
                if (!proceed) return;
            }

            try {
                btnExportQuery.disabled = true;
                btnExportQuery.innerHTML = '<span class="spinner-border spinner-border-sm me-1"></span>Exporting...';

                await downloadFile(`${API_BASE_URL}/admin/export/excel/`, 'Query_Results.xlsx', {
                    method: 'POST',
                    body: JSON.stringify({ student_ids: uniqueStudentIds })
                });

                showToast('Query results exported successfully.', 'success');
            } catch (error) {
                console.error("Export Error:", error);
                showToast("An error occurred during export", "danger");
            } finally {
                btnExportQuery.disabled = false;
                btnExportQuery.innerHTML = '<i class="bi bi-download me-1"></i>Export Results';
            }
        });
    }

    if (queryBuilderForm) {
        queryBuilderForm.addEventListener('reset', () => {
            currentQueryStudentIds = []; currentQueryTruncated = false;
            if (queryResultCount) queryResultCount.textContent = '0';
            if (queryResultsBody) {
                queryResultsBody.innerHTML = '<tr><td colspan="5" class="text-center text-muted py-5">Run a query to view results.</td></tr>';
            }
            if (btnExportQuery) btnExportQuery.disabled = true;
        });
    }
    init();
});


