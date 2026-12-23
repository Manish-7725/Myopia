document.addEventListener('DOMContentLoaded', function () {
    // ============================================================
    // 1. SIDEBAR & LAYOUT
    // ============================================================
    // --- SIDEBAR TOGGLING LOGIC ---
    const sidebar = document.getElementById('sidebar');
    const mobileToggle = document.getElementById('mobileSidebarToggle');
    const desktopToggle = document.getElementById('desktopSidebarToggle');
    const closeBtn = document.querySelector('.btn-close-sidebar');
    const overlay = document.querySelector('.sidebar-overlay');

    const updateSidebarIcons = (isOpen) => {
        [mobileToggle, desktopToggle].forEach(btn => {
            if (!btn) return;
            const icon = btn.querySelector('i');
            if (!icon) return;

            icon.style.transition = 'transform 0.3s ease';
            if (isOpen) {
                icon.classList.remove('fa-bars');
                icon.classList.add('fa-xmark');
                icon.style.transform = 'rotate(90deg)';
            } else {
                icon.classList.remove('fa-xmark');
                icon.classList.add('fa-bars');
                icon.style.transform = 'rotate(0deg)';
            }
        });
    };

    const openSidebar = () => {
        if (sidebar) sidebar.classList.add('show');
        if (overlay) overlay.classList.add('show');
        updateSidebarIcons(true);
    };

    const closeSidebar = () => {
        if (sidebar) sidebar.classList.remove('show');
        if (overlay) overlay.classList.remove('show');
        updateSidebarIcons(false);
    };
    window.closeSidebar = closeSidebar;

    const toggleSidebar = () => {
        if (sidebar && sidebar.classList.contains('show')) closeSidebar();
        else openSidebar();
    };

    if (mobileToggle) mobileToggle.addEventListener('click', toggleSidebar);
    if (desktopToggle) desktopToggle.addEventListener('click', toggleSidebar);
    if (closeBtn) closeBtn.addEventListener('click', closeSidebar);
    if (overlay) overlay.addEventListener('click', closeSidebar);

    // ============================================================
    // 2. FORM STATE & NAVIGATION
    // ============================================================
    // --- FORM STATE MANAGEMENT ---
    // Handles toggling between List, Entry, and Success views in the Forms section
    const clearFaceCaptureState = () => {
        const faceInput = document.getElementById('face_image_input');
        if (faceInput) faceInput.value = '';
        const faceStatus = document.getElementById('face_capture_status');
        if (faceStatus) {
            faceStatus.textContent = 'No face captured yet.';
            faceStatus.classList.remove('text-success', 'fw-bold');
            faceStatus.classList.add('text-muted');
        }
    };

    window.switchFormState = (state) => {
        const listState = document.getElementById('formsListState');
        const entryState = document.getElementById('formsEntryState');
        const successState = document.getElementById('formsSuccessState');
        const bulkActions = document.getElementById('bulkActionsCard'); // Admin specific

        // Hide all states first
        if (listState) listState.style.display = 'none';
        if (entryState) entryState.style.display = 'none';
        if (successState) successState.style.display = 'none';
        if (bulkActions) bulkActions.style.display = 'none';

        // Show target state
        if (state === 'list') {
            if (listState) listState.style.display = 'block';
            // Refresh data if functions exist globally (User vs Admin dash)
            if (typeof window.fetchForms === 'function') {
                window.fetchForms(1);
            } else if (typeof window.renderForms === 'function') {
                window.renderForms(1);
            }
        } else if (state === 'entry') {
            if (entryState) entryState.style.display = 'block';
            // Reset form if exists
            const form = document.getElementById('myopiaForm');
            if (form) form.reset();
            clearFaceCaptureState();
            if (typeof window.loadSavedData === 'function') {
                window.loadSavedData();
            }
        } else if (state === 'success') {
            if (successState) successState.style.display = 'block';
        }
    };

    // Helper to navigate to forms section AND open the entry view directly
    window.openNewClinicalEntry = () => {
        // 1. Navigate to Forms Section
        if (typeof window.showSection === 'function') {
            const formsLink = document.getElementById('nav-forms-link');
            window.showSection('forms', formsLink);
        }
        // 2. Switch to Entry State
        window.switchFormState('entry');
    };

    // ============================================================
    // 3. SHARED RENDERERS (Cards, Overlays)
    // ============================================================
    // Renders the summary card for a visit in the timeline
    window.renderVisitCard = (v) => {
        const fragment = document.createDocumentFragment();
        
        if (v.ocular) {
            const sphRE = v.ocular.spherical_power_right_eye ?? v.ocular.spherical_equivalent_refraction_right_eye ?? '--';
            const sphLE = v.ocular.spherical_power_left_eye ?? v.ocular.spherical_equivalent_refraction_left_eye ?? '--';
            const col = createEl('div', { class: 'col-md-6' },
                createEl('div', { class: 'card card-body p-2 h-100 border-0 shadow-sm' },
                    createEl('h6', { class: 'fw-bold mb-1 text-primary', text: 'Vision (RE/LE)' }),
                    createEl('div', { text: `UCVA: ${v.ocular.uncorrectedvisual_acuity_right_eye || '--'} / ${v.ocular.uncorrectedvisual_acuity_left_eye || '--'}` }),
                    createEl('div', { text: `Sph Power: ${sphRE} / ${sphLE}` })
                )
            );
            fragment.appendChild(col);
        }
        if (v.lifestyle) {
            const outdoorVal = v.lifestyle.outdoor_duration || v.lifestyle.outdoor_time || '--';
            const screenVal = v.lifestyle.screen_time || v.lifestyle.primary_device || v.lifestyle.smart_device_use || '--';
            const col = createEl('div', { class: 'col-md-6' },
                createEl('div', { class: 'card card-body p-2 h-100 border-0 shadow-sm' },
                    createEl('h6', { class: 'fw-bold mb-1 text-success', text: 'Lifestyle' }),
                    createEl('div', { text: `Outdoor: ${outdoorVal}` }),
                    createEl('div', { text: `Screen: ${screenVal}` })
                )
            );
            fragment.appendChild(col);
        }
        
        if (!fragment.hasChildNodes()) {
            return '<div class="col-12 text-muted fst-italic">No detailed data recorded.</div>';
        }
        
        // Return innerHTML string for compatibility with existing template literals
        const div = document.createElement('div');
        div.appendChild(fragment);
        return div.innerHTML;
    };

    // Renders the full details overlay
    window.renderFullVisitOverlay = (visit) => {
        const container = createEl('div', { class: 'review-summary' });
        
        container.appendChild(createEl('div', { class: 'bg-white p-4 rounded-3 mb-4 shadow-sm border border-light d-flex justify-content-between align-items-center' },
            createEl('div', {},
                createEl('h4', { class: 'fw-bold m-0 text-dark', text: 'Visit Details' }),
                createEl('div', { class: 'text-muted small mt-1', text: `Date: ${visit.visit_date}` })
            ),
            createEl('button', { class: 'btn btn-outline-secondary', onclick: 'closeFullVisitView()', text: 'Back' })
        ));

        const createSection = (title, data) => {
            if (!data) return null;
            const row = createEl('div', { class: 'row' });
            let hasData = false;
            for (const [key, value] of Object.entries(data)) {
                if (value === null || value === '' || value === undefined) continue;
                hasData = true;
                const label = key.replace(/_/g, ' ').replace(/\b\w/g, l => l.toUpperCase());
                row.appendChild(createEl('div', { class: 'col-md-6 mb-3' },
                    createEl('div', { class: 'text-muted small text-uppercase fw-bold', style: { fontSize: '0.7rem', letterSpacing: '0.05em' }, text: label }),
                    createEl('div', { class: 'fw-semibold text-dark text-break', text: String(value) })
                ));
            }
            
            if (!hasData) return null;
            
            return createEl('div', { class: 'bg-white p-4 rounded-3 mb-4 shadow-sm border border-light' },
                createEl('h6', { class: 'fw-bold text-dark border-bottom pb-3 mb-3', text: title }),
                row
            );
        };

        const sections = [
            { title: 'Ocular Examination', data: visit.ocular },
            { title: 'Lifestyle', data: visit.lifestyle },
            { title: 'Environment', data: visit.environment },
            { title: 'Clinical History', data: visit.history },
            { title: 'Awareness', data: visit.awareness }
        ];

        sections.forEach(sec => {
            const el = createSection(sec.title, sec.data);
            if (el) container.appendChild(el);
        });

        return container;
    };

    window.closeFullVisitView = () => {
        const popup = document.getElementById('popupInline');
        if (popup) popup.style.display = 'none';
        // Note: Re-opening the parent modal is handled by the caller or manually if needed, 
        // but typically we just hide the overlay. 
        // If we need to re-open the bootstrap modal, we can check for it.
        const detailModalEl = document.getElementById('studentDetailModal');
        if (detailModalEl && window.bootstrap) {
            const modal = bootstrap.Modal.getInstance(detailModalEl);
            if (modal) modal.show();
        }
    };

    // Shared Status Badge Logic
    window.getStatusBadgeClass = (status) => {
        switch (status) {
            case CONSTANTS.STATUS.ACTIVE:
            case CONSTANTS.STATUS.VALIDATED:
            case CONSTANTS.STATUS.COMPLETED:
                return 'bg-success';
            
            case CONSTANTS.STATUS.LOCKED:
            case CONSTANTS.STATUS.OVERDUE:
            case CONSTANTS.STATUS.REJECTED:
                return 'bg-danger';
            
            case CONSTANTS.STATUS.FLAGGED:
            case CONSTANTS.STATUS.DUE:
            case CONSTANTS.STATUS.PENDING:
                return 'bg-warning text-dark';
            
            case CONSTANTS.STATUS.INACTIVE:
            case CONSTANTS.STATUS.DRAFT:
                return 'bg-secondary';
            
            case CONSTANTS.STATUS.SUBMITTED:
            case CONSTANTS.STATUS.SCHEDULED:
            default:
                return 'bg-primary';
        }
    };

    // --- DARK MODE TOGGLE ---
    const themeToggleBtn = document.getElementById('themeToggleBtn');
    
    const applyTheme = (isDark) => {
        if (isDark) {
            document.body.classList.add('dark-mode');
            document.documentElement.classList.add('dark-mode');
            document.documentElement.setAttribute('data-theme', 'dark');
            if (themeToggleBtn) themeToggleBtn.innerHTML = '<i class="bi bi-sun-fill"></i>';
        } else {
            document.body.classList.remove('dark-mode');
            document.documentElement.classList.remove('dark-mode');
            document.documentElement.setAttribute('data-theme', 'light');
            if (themeToggleBtn) themeToggleBtn.innerHTML = '<i class="bi bi-moon-fill"></i>';
        }
    };

    // Apply theme on load
    if (localStorage.getItem('theme') === 'dark') {
        applyTheme(true);
    }

    window.toggleTheme = () => {
        const isDark = !document.body.classList.contains('dark-mode');
        localStorage.setItem('theme', isDark ? 'dark' : 'light');
        applyTheme(isDark);
    };

    // Sync theme across tabs
    window.addEventListener('storage', (e) => {
        if (e.key === 'theme') {
            applyTheme(e.newValue === 'dark');
        }
    });

    // ============================================================
    // 4. STUDENT DETAIL MODAL LOGIC
    // ============================================================
    window.currentStudentVisits = [];

    window.viewStudentDetails = async (studentId) => {
        if (!studentId || studentId === 'undefined') {
            if (typeof showToast === 'function') showToast('Invalid student ID provided.', 'danger');
            return;
        }

        const modalEl = document.getElementById('studentDetailModal');
        if (modalEl) modalEl.removeAttribute('aria-hidden');

        let modal = null;
        if (window.bootstrap) {
            modal = bootstrap.Modal.getOrCreateInstance(modalEl);
            modal.show();
        }

        const nameEl = document.getElementById('detailStudentName');
        const timelineEl = document.getElementById('detailTimeline');
        if (nameEl) nameEl.textContent = 'Loading...';
        if (timelineEl) timelineEl.innerHTML = '<div class="text-center py-3"><div class="spinner-border text-primary"></div></div>';

        try {
            // Determine endpoint based on URL context (User vs Admin)
            const isUserDash = window.location.pathname.includes('user-dashboard');
            const endpoint = isUserDash 
                ? `${API_BASE_URL}/user/student/${studentId}/details/`
                : `${API_BASE_URL}/admin/student/${studentId}/`;

            const data = await makeApiRequest(endpoint);

            if (!data) return;

            // Populate Fields
            const safeTxt = (id, val) => { const el = document.getElementById(id); if(el) el.textContent = val || '--'; };
            
            if (nameEl) nameEl.textContent = data.name || 'Unknown';
            safeTxt('detailStudentID', `ID: ${data.student_id || '--'}`);
            safeTxt('detailAge', String(data.age));
            safeTxt('detailGender', data.gender);
            safeTxt('detailSchool', data.school_name || 'N/A');

            const btnRegisterFace = document.getElementById('btnRegisterFace');
            if (btnRegisterFace) {
                btnRegisterFace.dataset.studentId = data.student_id || studentId;
            }

            // Render Timeline
            window.currentStudentVisits = data.timeline || [];
            const countBadge = document.getElementById('visitCountBadge');
            
            if (countBadge) countBadge.textContent = `${window.currentStudentVisits.length} Visits`;
            
            if (!window.currentStudentVisits.length) {
                timelineEl.innerHTML = `
                    <div class="text-center py-5">
                        <div class="mb-3 text-muted opacity-50"><i class="bi bi-calendar-x" style="font-size: 3rem;"></i></div>
                        <h6 class="text-muted">No clinical history found.</h6>
                    </div>`;
                return;
            }

            timelineEl.innerHTML = window.currentStudentVisits.map((v, index) => {
                const isBaseline = v.visit_type === 'BASELINE';
                const icon = isBaseline ? 'bi-flag-fill' : 'bi-arrow-repeat';
                
                return `
                <div class="card mb-3 border shadow-sm visit-card">
                    <div class="card-header bg-white d-flex justify-content-between align-items-center py-3">
                        <div class="d-flex align-items-center gap-3">
                            <div class="rounded-circle ${isBaseline ? 'bg-primary text-white' : 'bg-info text-white'} d-flex align-items-center justify-content-center" style="width: 32px; height: 32px;">
                                <i class="bi ${icon} small"></i>
                            </div>
                            <div>
                                <div class="fw-bold text-dark">${v.visit_type || 'VISIT'}</div>
                                <div class="small text-muted"><i class="bi bi-calendar3 me-1"></i>${v.visit_date || 'Unknown Date'}</div>
                            </div>
                        </div>
                        <button class="btn btn-sm btn-light border" onclick="viewFullVisitDetails(${index})">
                            View Details <i class="bi bi-chevron-right ms-1"></i>
                        </button>
                    </div>
                    <div class="card-body bg-light bg-opacity-25">
                        <div class="row g-3">
                            ${typeof window.renderVisitCard === 'function' ? window.renderVisitCard(v) : '<div class="col-12 text-muted">No summary available.</div>'}
                        </div>
                    </div>
                </div>
             `}).join('');

        } catch (e) {
            console.error(e);
            if (timelineEl) timelineEl.innerHTML = `<div class="alert alert-danger">Error: ${e.message || 'Failed to load details'}</div>`;
            if (typeof showToast === 'function') showToast(`Failed to load details: ${e.message}`, 'danger');
        }
    };

    window.viewFullVisitDetails = (index) => {
        const visit = window.currentStudentVisits[index];
        if (!visit) return;

        // Hide detail modal temporarily
        const detailModalEl = document.getElementById('studentDetailModal');
        if (window.bootstrap) {
            const detailModal = bootstrap.Modal.getInstance(detailModalEl);
            if (detailModal) detailModal.hide();
        }

        const popup = document.getElementById('popupInline');
        const contentDiv = document.getElementById('reviewContent');

        if (contentDiv) {
            contentDiv.innerHTML = '';
            const content = window.renderFullVisitOverlay(visit);
            if (content instanceof Node) {
                contentDiv.appendChild(content);
            } else {
                contentDiv.innerHTML = content || '';
            }
        }

        if (popup) {
            const footerBtns = popup.querySelectorAll('.review-footer .btn-outline-secondary, .review-footer .btn-success');
            footerBtns.forEach(b => b.style.display = 'none');
            popup.style.display = 'flex';
        }
    };

    // ============================================================
    // 5. CLINICAL FORM LOGIC (Entry)
    // ============================================================
    
    window.loadDynamicQuestions = async () => {
        try {
            const response = await makeApiRequest(`${API_BASE_URL}/forms/questions/`);
            const questions = response || [];

            document.querySelectorAll('.dynamic-question-col').forEach(el => el.remove());

            questions.forEach(q => {
                const sectionId = `collapse${q.section}`;
                const accordionBody = document.querySelector(`#${sectionId} .accordion-body`);
                if (!accordionBody) return;
                const container = accordionBody.querySelector('.row') || accordionBody.querySelector('.form-section-grid');
                if (!container) return;

                const col = document.createElement('div');
                col.className = container.classList.contains('form-section-grid')
                    ? 'input-card dynamic-question-col'
                    : 'col-md-6 dynamic-question-col';

                let inputHtml = '';
                const fieldName = `dynamic_${q.id}`;
                const safeLabel = escapeHtml(q.label);

                if (q.input_type === 'text') {
                    inputHtml = `<input type="text" class="form-control dynamic-field" name="${fieldName}" data-label="${safeLabel}">`;
                } else if (q.input_type === 'number') {
                    inputHtml = `<input type="number" class="form-control dynamic-field" name="${fieldName}" data-label="${safeLabel}">`;
                } else if (q.input_type === 'textarea') {
                    inputHtml = `<textarea class="form-control dynamic-field" name="${fieldName}" rows="2" data-label="${safeLabel}"></textarea>`;
                } else if (q.input_type === 'boolean') {
                    const fieldIdYes = `${fieldName}_yes`;
                    const fieldIdNo = `${fieldName}_no`;
                    inputHtml = `
                        <div class="d-flex gap-3 pt-2">
                            <div class="form-check">
                                <input class="form-check-input dynamic-field" type="radio" name="${fieldName}" value="Yes" data-label="${safeLabel}" id="${fieldIdYes}">
                                <label class="form-check-label" for="${fieldIdYes}">Yes</label>
                            </div>
                            <div class="form-check">
                                <input class="form-check-input dynamic-field" type="radio" name="${fieldName}" value="No" data-label="${safeLabel}" id="${fieldIdNo}">
                                <label class="form-check-label" for="${fieldIdNo}">No</label>
                            </div>
                        </div>`;
                }

                col.innerHTML = `<label class="form-label d-block">${safeLabel}</label>${inputHtml}`;
                container.appendChild(col);
            });
        } catch (e) {
            console.error("Failed to load dynamic questions", e);
        }
    };

    window.buildStudentPayload = (formElement) => {
        const formData = new FormData(formElement);
        const data = Object.fromEntries(formData.entries());
        const visitDate = data.visit_date || new Date().toISOString().split('T')[0];

        const parseString = (val) => (val && val.trim() !== '') ? val : null;
        const parseBool = (val) => val === 'true';
        const parseDecimalField = (value) => {
            if (value === null || value === undefined || value === '') return null;
            const parsed = parseFloat(value);
            return isNaN(parsed) ? null : parsed;
        };
        const getMultiSelect = (name) => {
            const values = formData.getAll(name);
            return values.length > 0 ? values.join(', ') : null;
        };

        // Collect Dynamic Responses
        const dynamicData = {};
        const dynamicInputs = formElement.querySelectorAll('.dynamic-field');
        const processedRadios = new Set();

        dynamicInputs.forEach(input => {
            if (input.type === 'radio') {
                if (processedRadios.has(input.name)) return;
                processedRadios.add(input.name);
                const checked = formElement.querySelector(`input[name="${input.name}"]:checked`);
                if (checked) dynamicData[input.dataset.label] = checked.value;
            } else {
                if (input.value) dynamicData[input.dataset.label] = input.value;
            }
        });

        return {
            name: String(data.full_name),
            face_image: parseString(data.face_image),
            age: parseInt(data.age, 10) || 0,
            gender: parseString(data.gender),
            visit_date: visitDate,
            school_name: parseString(data.school),
            height: parseDecimalField(data.height),
            weight: parseDecimalField(data.weight),
            parental_myopia: parseString(data.parental_myopia),
            num_siblings: parseDecimalField(data.num_siblings),
            birth_order: parseString(data.birth_order),
            siblings_myopia: parseDecimalField(data.siblings_myopia),
            ocular: {
                uncorrectedvisual_acuity_right_eye: parseString(data.ucva_re),
                uncorrectedvisual_acuity_left_eye: parseString(data.ucva_le),
                bestcorrectedvisual_acuity_right_eye: parseString(data.bcva_re),
                bestcorrectedvisual_acuity_left_eye: parseString(data.bcva_le),
                cycloplegic_auto_refraction_right_eye: parseString(data.cyclo_re),
                cycloplegic_auto_refraction_left_eye: parseString(data.cyclo_le),
                spherical_power_right_eye: parseString(data.sphere_re),
                spherical_power_left_eye: parseString(data.sphere_le),
                axial_length_right_eye: parseString(data.al_re),
                axial_length_left_eye: parseString(data.al_le),
                corneal_curvature_right_eye: parseString(data.k_re),
                corneal_curvature_left_eye: parseString(data.k_le),
                central_corneal_thickness_right_eye: parseString(data.cct_re),
                central_corneal_thickness_left_eye: parseString(data.cct_le),
                anterior_segment_finding_right_eye: parseString(data.ant_seg_re),
                anterior_segment_finding_left_eye: parseString(data.ant_seg_le),
                fundus_examination_finding_right_eye: parseString(data.fundus_re),
                fundus_examination_finding_left_eye: parseString(data.fundus_le),
                amblyopia_or_strabismus: parseBool(data.amblyopia)
            },
            lifestyle: {
                outdoor_time: parseString(data.outdoor_time),
                outdoor_duration: parseString(data.outdoor_duration),
                sun_exposure: parseString(data.sun_exposure),
                near_work_hours: parseString(data.near_work_hours),
                screen_time: parseString(data.screen_time),
                primary_device: parseString(data.primary_device),
                reading_distance: parseString(data.reading_distance),
                viewing_posture_ratio: parseString(data.viewing_posture_ratio),
                dietary_habit: getMultiSelect('dietary_habit'),
                dietary_other: parseString(data.dietary_other),
                sleep_duration: parseString(data.sleep_duration),
                usual_bedtime: parseString(data.usual_bedtime)
            },
            environment: {
                school_type: parseString(data.school_type),
                classroom_strength: parseString(data.classroom_strength),
                seating_position: parseString(data.seating_position),
                teaching_methodology: parseString(data.teaching_methodology),
                lighting: parseString(data.lighting),
                sunlight_source: parseString(data.sunlight_source)
            },
            history: {
                diagnosed_earlier: parseBool(data.diagnosed_earlier),
                age_at_diagnosis: parseDecimalField(data.age_at_diagnosis),
                power_changed_last_3yrs: parseBool(data.power_changed_last_3yrs),
                compliance: parseString(data.compliance),
                previous_re: parseDecimalField(data.previous_re),
                previous_le: parseDecimalField(data.previous_le),
                current_re: parseDecimalField(data.current_re),
                current_le: parseDecimalField(data.current_le)
            },
            awareness: {
                aware_eye_strain: parseBool(data.aware_eye_strain),
                access_to_vision_care: parseBool(data.access_to_vision_care),
                follows_preventive_measures: parseString(data.follows_preventive_measures),
                source_of_awareness: getMultiSelect('source_of_awareness'),
                source_other: parseString(data.source_other)
            },
            dynamic_responses: dynamicData
        };
    };

    // UI Toggles
    window.toggleDateInput = () => {
        const switchEl = document.getElementById('backdateSwitch');
        const dateInput = document.getElementById('visitDateInput');
        if (switchEl && dateInput) {
            if (switchEl.checked) {
                dateInput.removeAttribute('readonly');
                dateInput.max = new Date().toISOString().split('T')[0];
            } else {
                dateInput.value = new Date().toISOString().split('T')[0];
                dateInput.setAttribute('readonly', 'true');
            }
        }
    };

    window.toggleDietaryOther = () => {
        const chk = document.getElementById('dietary_other_check');
        const txt = document.getElementById('dietary_other_text');
        if (chk && txt) {
            txt.style.display = chk.checked ? 'inline-block' : 'none';
            if (!chk.checked) txt.value = '';
        }
    };

    window.toggleSourceOther = () => {
        const chk = document.getElementById('source_other_check');
        const txt = document.getElementById('source_other_text');
        if (chk && txt) {
            txt.style.display = chk.checked ? 'inline-block' : 'none';
            if (!chk.checked) txt.value = '';
        }
    };

    window.toggleMyopiaHistory = () => {
        const radios = document.getElementsByName('diagnosed_earlier');
        const container = document.getElementById('myopia_history_details');
        let isYes = false;
        for (const r of radios) {
            if (r.checked && r.value === 'true') isYes = true;
        }
        if (container) container.style.display = isYes ? 'block' : 'none';
    };

    window.autoSaveForm = () => {
        const form = document.getElementById('myopiaForm');
        if (!form) return;
        const payload = window.buildStudentPayload(form);
        safeSessionStorage.setItem('autoSavedMyopiaForm', JSON.stringify(payload));
        const indicator = document.getElementById('autoSaveIndicator');
        if (indicator) {
            indicator.textContent = 'Saving...';
            indicator.style.opacity = '1';
            setTimeout(() => {
                indicator.textContent = `Saved at ${new Date().toLocaleTimeString()}`;
                setTimeout(() => { indicator.style.opacity = '0'; }, 2000);
            }, 1000);
        }
    };

    window.loadSavedData = () => {
        const savedData = safeSessionStorage.getItem('autoSavedMyopiaForm');
        if (!savedData) return;
        const payload = JSON.parse(savedData);
        const form = document.getElementById('myopiaForm');
        if (!form) return;

        const setVal = (name, value) => {
            if (value === null || value === undefined) return;
            const el = form.elements[name];
            if (el) {
                if (el.type === 'radio') {
                    const items = form.elements[name];
                    if (items.length) {
                        for (const item of items) {
                            if (item.value === String(value)) item.checked = true;
                        }
                    }
                } else if (el.type === 'checkbox') {
                    el.checked = value;
                } else {
                    el.value = value;
                }
            }
        };

        const setMultiSelect = (name, value) => {
            if (!value) return;
            const values = value.split(', ');
            const checkboxes = form.elements[name];
            if (checkboxes && checkboxes.length) {
                checkboxes.forEach(cb => {
                    if (values.includes(cb.value)) cb.checked = true;
                });
            }
        };

        // Map payload back to form fields
        setVal('full_name', payload.name);
        setVal('age', payload.age);
        setVal('gender', payload.gender);
        setVal('school', payload.school_name);
        setVal('height', payload.height);
        setVal('weight', payload.weight);
        setVal('parental_myopia', payload.parental_myopia);
        setVal('num_siblings', payload.num_siblings);
        setVal('birth_order', payload.birth_order);
        setVal('siblings_myopia', payload.siblings_myopia);

        if (payload.visit_date) {
            setVal('visit_date', payload.visit_date);
            const today = new Date().toISOString().split('T')[0];
            const switchEl = document.getElementById('backdateSwitch');
            if (switchEl && payload.visit_date !== today) {
                switchEl.checked = true;
                window.toggleDateInput();
            }
        }

        if (payload.ocular) {
            const ocularMap = {
                ucva_re: 'uncorrectedvisual_acuity_right_eye',
                ucva_le: 'uncorrectedvisual_acuity_left_eye',
                bcva_re: 'bestcorrectedvisual_acuity_right_eye',
                bcva_le: 'bestcorrectedvisual_acuity_left_eye',
                cyclo_re: 'cycloplegic_auto_refraction_right_eye',
                cyclo_le: 'cycloplegic_auto_refraction_left_eye',
                sphere_re: 'spherical_power_right_eye',
                sphere_le: 'spherical_power_left_eye',
                al_re: 'axial_length_right_eye',
                al_le: 'axial_length_left_eye',
                k_re: 'corneal_curvature_right_eye',
                k_le: 'corneal_curvature_left_eye',
                cct_re: 'central_corneal_thickness_right_eye',
                cct_le: 'central_corneal_thickness_left_eye',
                ant_seg_re: 'anterior_segment_finding_right_eye',
                ant_seg_le: 'anterior_segment_finding_left_eye',
                fundus_re: 'fundus_examination_finding_right_eye',
                fundus_le: 'fundus_examination_finding_left_eye',
                amblyopia: 'amblyopia_or_strabismus'
            };
            Object.entries(ocularMap).forEach(([formName, payloadKey]) => setVal(formName, payload.ocular[payloadKey]));
        }
        if (payload.lifestyle) Object.entries(payload.lifestyle).forEach(([key, value]) => key === 'dietary_habit' ? setMultiSelect(key, value) : setVal(key, value));
        if (payload.environment) Object.entries(payload.environment).forEach(([key, value]) => setVal(key, value));
        if (payload.history) Object.entries(payload.history).forEach(([key, value]) => setVal(key, value));
        if (payload.awareness) Object.entries(payload.awareness).forEach(([key, value]) => key === 'source_of_awareness' ? setMultiSelect(key, value) : setVal(key, value));

        if (payload.dynamic_responses) {
            Object.entries(payload.dynamic_responses).forEach(([label, value]) => {
                const inputs = document.querySelectorAll(`.dynamic-field[data-label="${label}"]`);
                inputs.forEach(input => {
                    if (input.type === 'radio') {
                        if (input.value === value) input.checked = true;
                    } else {
                        input.value = value;
                    }
                });
            });
        }

        if (typeof window.toggleMyopiaHistory === 'function') window.toggleMyopiaHistory();
        if (typeof window.toggleDietaryOther === 'function') window.toggleDietaryOther();
        if (typeof window.toggleSourceOther === 'function') window.toggleSourceOther();

        showToast('Loaded previously auto-saved data.', 'info');
    };

    window.resetFullForm = () => {
        if (confirm("Are you sure you want to clear all form data?")) {
            const form = document.getElementById('myopiaForm');
            if (form) form.reset();
            clearFaceCaptureState();
            safeSessionStorage.removeItem('autoSavedMyopiaForm');
            if (typeof showToast === 'function') showToast('Form cleared.', 'info');
        }
    };

    // --- INITIALIZATION FOR CLINICAL FORM ---
    const form = document.getElementById('myopiaForm');
    if (form) {
        form.addEventListener('submit', (e) => e.preventDefault());
        
        const attachListener = (id, event, handler) => {
            const el = document.getElementById(id);
            if (el) el.addEventListener(event, handler);
        };

        attachListener('backdateSwitch', 'change', window.toggleDateInput);
        attachListener('dietary_other_check', 'change', window.toggleDietaryOther);
        attachListener('source_other_check', 'change', window.toggleSourceOther);
        attachListener('resetFormBtn', 'click', window.resetFullForm);
        attachListener('reviewFormBtn', 'click', window.reviewForm);

        const historyRadios = document.getElementsByName('diagnosed_earlier');
        Array.from(historyRadios).forEach(radio => radio.addEventListener('change', window.toggleMyopiaHistory));

        const dateInput = document.getElementById('visitDateInput');
        if (dateInput && !dateInput.value) dateInput.value = new Date().toISOString().split('T')[0];

        form.addEventListener('input', debounce(window.autoSaveForm, 2000));

        if (typeof window.loadDynamicQuestions === 'function') {
            window.loadDynamicQuestions().then(() => {
                if (typeof window.loadSavedData === 'function') window.loadSavedData();
            });
        }
    }

    // ============================================================
    // 6. REVIEW OVERLAY LOGIC
    // ============================================================
    window.reviewForm = () => {
        const form = document.getElementById('myopiaForm');
        
        if (!form.checkValidity()) { 
            // Find the first invalid element
            const invalidEl = form.querySelector(':invalid');
            if (invalidEl) {
                // Find the parent accordion collapse element
                const collapse = invalidEl.closest('.accordion-collapse');
                
                // If it exists and is not visible, open it
                if (collapse && !collapse.classList.contains('show') && typeof bootstrap !== 'undefined') {
                    const bsCollapse = bootstrap.Collapse.getOrCreateInstance(collapse);
                    bsCollapse.show();
                    // Wait for animation to start/finish slightly before focusing
                    setTimeout(() => invalidEl.focus(), 300);
                } else {
                    invalidEl.focus();
                }
            }
            form.reportValidity(); 
            return; 
        }

        const payload = window.buildStudentPayload(form);
        const popup = document.getElementById('popupInline');
        const reviewContent = document.getElementById('reviewContent');
        
        if (reviewContent) {
            reviewContent.innerHTML = '';
            const content = window.renderFullVisitOverlay(payload); // Reuse renderer
            if (content instanceof Node) reviewContent.appendChild(content);
        }

        if (popup) {
            const footerBtns = popup.querySelectorAll('.review-footer .btn-outline-secondary, .review-footer .btn-success');
            footerBtns.forEach(b => b.style.display = '');
            popup.style.display = 'flex';
        }
    };

    window.editForm = () => {
        const popup = document.getElementById('popupInline');
        if (popup) popup.style.display = 'none';
    };
    window.closeReview = window.editForm;

    window.finalSubmit = async () => {
        const form = document.getElementById('myopiaForm');
        const confirmBtn = document.querySelector('#popupInline .btn-success');
        const originalText = confirmBtn ? confirmBtn.innerHTML : 'Confirm';

        if (confirmBtn) {
            confirmBtn.disabled = true;
            confirmBtn.innerHTML = '<span class="spinner-border spinner-border-sm"></span> Sending...';
        }

        try {
            const payload = window.buildStudentPayload(form);
            const response = await makeApiRequest(`${API_BASE_URL}/forms/submit-student/`, {
                method: 'POST',
                body: JSON.stringify(payload),
                description: `Baseline: ${payload.name}`
            });

            if (response && (response.status === 'success' || response.status === 'queued')) {
                window.editForm(); // Close popup
                if (window.safeSessionStorage) safeSessionStorage.removeItem('autoSavedMyopiaForm');

                const setTxt = (id, val) => { const el = document.getElementById(id); if (el) el.textContent = val; };
                setTxt('successFormId', response.status === 'queued' ? 'Pending Sync' : response.student_id);
                setTxt('successFormName', payload.name);
                setTxt('successFormDate', payload.visit_date);
                setTxt('successFormSchool', payload.school_name || 'N/A');

                if (typeof window.switchFormState === 'function') window.switchFormState('success');
                form.reset();
                clearFaceCaptureState();
                if (typeof showToast === 'function') showToast('Form submitted successfully!', 'success');
            }
        } catch (error) {
            console.error(error);
            if (typeof showToast === 'function') showToast(error.message || 'Submission failed', 'error');
        } finally {
            if (confirmBtn) {
                confirmBtn.disabled = false;
                confirmBtn.innerHTML = originalText;
            }
        }
    };

    // ============================================================
    // 7. FOLLOW-UP MODAL LOGIC
    // ============================================================
    window.toggleFuDateInput = () => {
        const switchEl = document.getElementById('fuBackdateSwitch');
        const dateInput = document.getElementById('fuVisitDate');
        if (switchEl && dateInput) {
            if (switchEl.checked) {
                dateInput.removeAttribute('readonly');
                dateInput.max = new Date().toISOString().split('T')[0];
            } else {
                dateInput.value = new Date().toISOString().split('T')[0];
                dateInput.setAttribute('readonly', 'true');
            }
        }
    };

    window.openNewFollowup = (studentId = '') => {
        const form = document.getElementById('followupForm');
        if (form) form.reset();
        
        const idInput = document.getElementById('fuStudentId');
        if (idInput && studentId) idInput.value = studentId;
        
        const dateInput = document.getElementById('fuVisitDate');
        const switchEl = document.getElementById('fuBackdateSwitch');
        if (dateInput) {
            dateInput.value = new Date().toISOString().split('T')[0];
            dateInput.setAttribute('readonly', 'true');
        }
        if (switchEl) switchEl.checked = false;

        const modalEl = document.getElementById('followupModal');
        if (modalEl && window.bootstrap) {
            const modal = bootstrap.Modal.getOrCreateInstance(modalEl);
            modal.show();
        }
    };

    window.handleFollowupSubmit = async (event) => {
        if (event) event.preventDefault();
        const form = document.getElementById('followupForm');
        const submitBtn = document.getElementById('followupSubmitBtn');
        
        if (!form.checkValidity()) { form.reportValidity(); return; }

        const formData = new FormData(form);
        const payload = {
            student_id: formData.get('fuStudentId'),
            visit_date: formData.get('fuVisitDate') || new Date().toISOString().split('T')[0],
            ocular: {
                uncorrectedvisual_acuity_right_eye: formData.get('ucva_re'),
                uncorrectedvisual_acuity_left_eye: formData.get('ucva_le'),
                bestcorrectedvisual_acuity_right_eye: formData.get('bcva_re'),
                bestcorrectedvisual_acuity_left_eye: formData.get('bcva_le'),
                cycloplegic_auto_refraction_right_eye: formData.get('cycloplegic_auto_refraction_right_eye'),
                cycloplegic_auto_refraction_left_eye: formData.get('cycloplegic_auto_refraction_left_eye'),
                axial_length_right_eye: formData.get('axial_length_re'),
                axial_length_left_eye: formData.get('axial_length_le'),
                corneal_curvature_right_eye: formData.get('keratometry_re'),
                corneal_curvature_left_eye: formData.get('keratometry_le'),
                central_corneal_thickness_right_eye: formData.get('cct_re'),
                central_corneal_thickness_left_eye: formData.get('cct_le'),
                anterior_segment_finding_right_eye: formData.get('anterior_segment_re'),
                anterior_segment_finding_left_eye: formData.get('anterior_segment_le'),
                fundus_examination_finding_right_eye: formData.get('fundus_findings_re'),
                fundus_examination_finding_left_eye: formData.get('fundus_findings_le'),
                amblyopia_or_strabismus: formData.get('amblyopia_or_strabismus') === 'true',
            }
        };

        if (submitBtn) {
            submitBtn.disabled = true;
            submitBtn.innerHTML = `<span class="spinner-border spinner-border-sm"></span> Submitting...`;
        }

        try {
            const res = await makeApiRequest(`${API_BASE_URL}/forms/submit-followup/`, {
                method: 'POST',
                body: JSON.stringify(payload),
                description: `Follow-up: ${formData.get('fuStudentId')}`
            });

            const modalEl = document.getElementById('followupModal');
            if (modalEl && window.bootstrap) {
                const modal = bootstrap.Modal.getInstance(modalEl);
                if (modal) modal.hide();
            }

            if (res.status === 'queued') {
                if (typeof showToast === 'function') showToast('Follow-up queued for offline submission.', 'info');
            } else {
                if (typeof showToast === 'function') showToast('Follow-up submitted successfully!', 'success');
            }

            if (typeof window.renderFollowups === 'function') window.renderFollowups();
            if (typeof window.fetchFollowups === 'function') window.fetchFollowups(1);

        } catch (error) {
            console.error("Follow-up submission error:", error);
            if (typeof showToast === 'function') showToast(error.message || "Failed to submit follow-up", 'danger');
        } finally {
            if (submitBtn) {
                submitBtn.disabled = false;
                submitBtn.textContent = 'Submit';
            }
        }
    };

    window.reviewFollowup = () => {
        const form = document.getElementById('followupForm');
        if (!form.checkValidity()) { form.reportValidity(); return; }
        
        const formData = new FormData(form);
        const getVal = (name) => { const val = formData.get(name); return (val && val.trim() !== '') ? val : null; };

        // Construct a temporary visit object for the renderer
        const visit = {
            visit_date: getVal('fuVisitDate') || 'Today',
            ocular: {
                uncorrectedvisual_acuity_right_eye: getVal('ucva_re'),
                uncorrectedvisual_acuity_left_eye: getVal('ucva_le'),
                bestcorrectedvisual_acuity_right_eye: getVal('bcva_re'),
                bestcorrectedvisual_acuity_left_eye: getVal('bcva_le'),
                cycloplegic_auto_refraction_right_eye: getVal('cycloplegic_auto_refraction_right_eye'),
                cycloplegic_auto_refraction_left_eye: getVal('cycloplegic_auto_refraction_left_eye'),
                axial_length_right_eye: getVal('axial_length_re'),
                axial_length_left_eye: getVal('axial_length_le'),
                corneal_curvature_right_eye: getVal('keratometry_re'),
                corneal_curvature_left_eye: getVal('keratometry_le'),
                central_corneal_thickness_right_eye: getVal('cct_re'),
                central_corneal_thickness_left_eye: getVal('cct_le'),
                anterior_segment_finding_right_eye: getVal('anterior_segment_re'),
                anterior_segment_finding_left_eye: getVal('anterior_segment_le'),
                fundus_examination_finding_right_eye: getVal('fundus_findings_re'),
                fundus_examination_finding_left_eye: getVal('fundus_findings_le'),
                amblyopia_or_strabismus: formData.get('amblyopia_or_strabismus') === 'true' ? 'Yes' : 'No'
            }
        };

        const contentDiv = document.getElementById('followupReviewContent');
        if (contentDiv) {
            contentDiv.innerHTML = '';
            const content = window.renderFullVisitOverlay(visit);
            if (content instanceof Node) contentDiv.appendChild(content);
        }

        const overlay = document.getElementById('followupReviewOverlay');
        if (overlay) overlay.style.display = 'flex';
    };

    window.closeFollowupReview = () => {
        const overlay = document.getElementById('followupReviewOverlay');
        if (overlay) overlay.style.display = 'none';
    };

    window.editFollowup = () => {
        window.closeFollowupReview();
    };

    // Attach Followup Listeners
    const fuSubmitBtn = document.getElementById('followupSubmitBtn');
    if (fuSubmitBtn) fuSubmitBtn.addEventListener('click', window.handleFollowupSubmit);
    
    const fuFinalBtn = document.getElementById('followupFinalSubmitBtn');
    if (fuFinalBtn) {
        fuFinalBtn.addEventListener('click', () => {
            window.closeFollowupReview();
            window.handleFollowupSubmit();
        });
    }

    // Student ID Autocomplete for Followup
    const fuStudentInput = document.getElementById('fuStudentId');
    const suggestionsBox = document.getElementById('fuStudentSuggestions');

    if (fuStudentInput && suggestionsBox) {
        fuStudentInput.addEventListener('input', debounce(async (e) => {
            const query = e.target.value.trim();
            if (query.length < 2) { suggestionsBox.style.display = 'none'; return; }

            const isUserDash = window.location.pathname.includes('user-dashboard');
            const endpoint = isUserDash 
                ? `${API_BASE_URL}/user/students/?search=${encodeURIComponent(query)}`
                : `${API_BASE_URL}/admin/students/?q=${encodeURIComponent(query)}`;

            try {
                const data = await makeApiRequest(endpoint, { method: 'GET' });
                const results = data.results || [];
                suggestionsBox.innerHTML = '';
                if (results.length > 0) {
                    results.forEach(student => {
                        const item = document.createElement('a');
                        item.href = '#';
                        item.className = 'list-group-item list-group-item-action small';
                        item.innerHTML = `
                            <div class="fw-bold text-dark">${escapeHtml(student.name)}</div>
                            <div class="text-muted" style="font-size: 0.75rem;">${escapeHtml(student.student_id)} | ${escapeHtml(student.school_name || 'No School')}</div>
                        `;
                        item.onclick = (ev) => {
                            ev.preventDefault();
                            fuStudentInput.value = student.student_id;
                            suggestionsBox.style.display = 'none';
                        };
                        suggestionsBox.appendChild(item);
                    });
                    suggestionsBox.style.display = 'block';
                } else {
                    suggestionsBox.style.display = 'none';
                }
            } catch (err) { console.error("Search failed", err); }
        }, 300));

        document.addEventListener('click', (e) => {
            if (!fuStudentInput.contains(e.target) && !suggestionsBox.contains(e.target)) {
                suggestionsBox.style.display = 'none';
            }
        });
    }
});
