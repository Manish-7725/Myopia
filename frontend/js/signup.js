/**
 * Signup page logic — handles registration form + OTP verification.
 * Uses the existing backend endpoints:
 *   POST /api/signup/           → creates user, sends OTP email
 *   POST /api/signup/verify-otp/ → verifies OTP, activates account
 *   POST /api/signup/resend-otp/ → resends OTP email
 */
document.addEventListener('DOMContentLoaded', function () {

    // ── DOM references ──────────────────────────────────────────────────────
    const signupForm      = document.getElementById('signupForm');
    const signupBtn       = document.getElementById('signupBtn');
    const signupError     = document.getElementById('signupError');

    const signupView      = document.getElementById('signupView');
    const otpView         = document.getElementById('otpView');

    const otpEmailDisplay = document.getElementById('otpEmailDisplay');
    const otpInputs       = document.querySelectorAll('#otpInputs input');
    const otpError        = document.getElementById('otpError');
    const verifyOtpBtn    = document.getElementById('verifyOtpBtn');
    const resendInfo      = document.getElementById('resendInfo');
    const resendLink      = document.getElementById('resendLink');
    const resendCountdown = document.getElementById('resendCountdown');

    const headerTitle     = document.getElementById('headerTitle');
    const headerSubtitle  = document.getElementById('headerSubtitle');

    let currentEmail = '';
    let resendTimer  = null;

    // ── View switching ──────────────────────────────────────────────────────
    function showView(viewEl) {
        document.querySelectorAll('.view-container > div').forEach(v => v.classList.remove('active'));
        viewEl.classList.add('active');
    }

    // ── Error display helpers ───────────────────────────────────────────────
    function showError(el, msg) {
        el.textContent = msg;
        el.classList.remove('d-none');
    }
    function hideError(el) {
        el.textContent = '';
        el.classList.add('d-none');
    }

    // ── Toggle password visibility ──────────────────────────────────────────
    document.querySelectorAll('.toggle-password').forEach(icon => {
        icon.addEventListener('click', function () {
            const target = document.getElementById(this.dataset.target);
            if (!target) return;
            const isPassword = target.type === 'password';
            target.type = isPassword ? 'text' : 'password';
            this.classList.toggle('bi-eye', !isPassword);
            this.classList.toggle('bi-eye-slash', isPassword);
        });
    });

    // ── Extract API error message ───────────────────────────────────────────
    function extractError(data) {
        if (!data) return 'An unexpected error occurred.';
        let parsed = data;
        if (typeof parsed === 'string') {
            const trimmed = parsed.trim();
            if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
                try {
                    parsed = JSON.parse(trimmed);
                } catch (_) {
                    return parsed;
                }
            } else {
                return parsed;
            }
        }
        if (Array.isArray(parsed)) {
            return parsed.map(item => extractError(item)).join(', ') || 'An unexpected error occurred.';
        }
        if (typeof parsed !== 'object') return String(parsed);
        for (const key of ['error', 'detail', 'message', 'non_field_errors']) {
            if (parsed[key]) {
                return Array.isArray(parsed[key]) ? parsed[key].join(', ') : String(parsed[key]);
            }
        }
        // Field-level errors
        const parts = Object.entries(parsed).map(([k, v]) =>
            `${k}: ${Array.isArray(v) ? v.join(', ') : v}`
        );
        return parts.length ? parts.join('\n') : 'An unexpected error occurred.';
    }

    // ═══════════════════════════════════════════════════════════════════════
    // 1. SIGNUP FORM SUBMISSION
    // ═══════════════════════════════════════════════════════════════════════
    signupForm.addEventListener('submit', async function (e) {
        e.preventDefault();
        hideError(signupError);

        const firstName       = document.getElementById('firstName').value.trim();
        const lastName        = document.getElementById('lastName').value.trim();
        const username        = document.getElementById('username').value.trim();
        const email           = document.getElementById('email').value.trim();
        const password        = document.getElementById('password').value;
        const confirmPassword = document.getElementById('confirmPassword').value;

        // Client-side validation
        if (!firstName || !username || !email || !password || !confirmPassword) {
            return showError(signupError, 'Please fill in all required fields.');
        }
        if (password.length < 8) {
            return showError(signupError, 'Password must be at least 8 characters.');
        }
        if (password !== confirmPassword) {
            return showError(signupError, 'Passwords do not match.');
        }

        signupBtn.disabled = true;
        signupBtn.textContent = 'Creating account…';

        try {
            const data = await makeApiRequest(`${API_BASE_URL}/signup/`, {
                method: 'POST',
                body: JSON.stringify({
                    first_name: firstName,
                    last_name: lastName,
                    username,
                    email,
                    password,
                    confirm_password: confirmPassword,
                }),
                skipAuth: true
            });

            // Success — switch to OTP view
            currentEmail = data.email || email;
            otpEmailDisplay.textContent = currentEmail;
            headerTitle.textContent = 'Verify your email';
            headerSubtitle.textContent = data.otp_sent === false
                ? 'Account created, but the verification email could not be sent.'
                : 'Enter the 6-digit code we sent to your inbox.';
            showView(otpView);
            if (data.otp_sent === false) {
                showError(otpError, data.message || 'Verification email could not be sent — please click "Resend OTP".');
            } else {
                startResendTimer();
            }
            otpInputs[0].focus();

        } catch (err) {
            showError(signupError, extractError(err.message || 'Network error. Is the server running?'));
        } finally {
            signupBtn.disabled = false;
            signupBtn.textContent = 'Create account';
        }
    });

    // ═══════════════════════════════════════════════════════════════════════
    // 2. OTP INPUT — auto-advance & backspace
    // ═══════════════════════════════════════════════════════════════════════
    otpInputs.forEach((input, idx) => {
        input.addEventListener('input', function () {
            // Only allow digits
            this.value = this.value.replace(/\D/g, '');
            if (this.value && idx < otpInputs.length - 1) {
                otpInputs[idx + 1].focus();
            }
            // Auto-submit when all 6 digits entered
            if (idx === otpInputs.length - 1 && this.value) {
                // verifyOtp();
            }
        });

        input.addEventListener('keydown', function (e) {
            if (e.key === 'Backspace' && !this.value && idx > 0) {
                otpInputs[idx - 1].focus();
            }
        });

        // Handle paste — fill all 6 fields from a pasted code
        input.addEventListener('paste', function (e) {
            e.preventDefault();
            const pasted = (e.clipboardData.getData('text') || '').replace(/\D/g, '').slice(0, 6);
            pasted.split('').forEach((ch, i) => {
                if (otpInputs[i]) otpInputs[i].value = ch;
            });
            if (pasted.length === 6) verifyOtp();
            else if (pasted.length > 0) otpInputs[Math.min(pasted.length, 5)].focus();
        });
    });

    // ═══════════════════════════════════════════════════════════════════════
    // 3. OTP VERIFICATION
    // ═══════════════════════════════════════════════════════════════════════
    verifyOtpBtn.addEventListener('click', verifyOtp);

    async function verifyOtp() {
        hideError(otpError);
        const code = Array.from(otpInputs).map(i => i.value).join('');

        if (code.length < 6) {
            return showError(otpError, 'Please enter the complete 6-digit code.');
        }

        verifyOtpBtn.disabled = true;
        verifyOtpBtn.textContent = 'Verifying…';

        try {
            const data = await makeApiRequest(`${API_BASE_URL}/signup/verify-otp/`, {
                method: 'POST',
                body: JSON.stringify({ email: currentEmail, otp: code }),
                skipAuth: true
            });

            // Success — show message then redirect to login
            if (window.Swal) {
                Swal.fire({
                    icon: 'success',
                    title: 'Email Verified!',
                    text: 'Your account is now active. You can log in.',
                    confirmButtonColor: '#0ea5e9',
                    confirmButtonText: 'Go to Login',
                    timer: 3000,
                    timerProgressBar: true
                }).then(() => {
                    window.location.href = '/login/?verified=1';
                });
            } else {
                alert("Email Verified! Redirecting to login...");
                window.location.href = '/login/?verified=1';
            }

        } catch (err) {
            // Clear fields on failure so user can re-enter
            otpInputs.forEach(i => (i.value = ''));
            otpInputs[0].focus();
            showError(otpError, extractError(err.message || 'Network error. Is the server running?'));
        } finally {
            verifyOtpBtn.disabled = false;
            verifyOtpBtn.textContent = 'Verify';
        }
    }

    // ═══════════════════════════════════════════════════════════════════════
    // 4. RESEND OTP — with 60-second cooldown
    // ═══════════════════════════════════════════════════════════════════════
    resendLink.addEventListener('click', async function (e) {
        e.preventDefault();
        hideError(otpError);

        resendLink.classList.add('d-none');
        resendInfo.classList.remove('d-none');
        resendInfo.textContent = 'Sending…';

        try {
            const data = await makeApiRequest(`${API_BASE_URL}/signup/resend-otp/`, {
                method: 'POST',
                body: JSON.stringify({ email: currentEmail }),
                skipAuth: true
            });

            hideError(otpError);
            headerSubtitle.textContent = data.message || 'A new 6-digit verification code has been sent to your inbox.';

            // Reset OTP fields
            otpInputs.forEach(i => (i.value = ''));
            otpInputs[0].focus();
            startResendTimer();

        } catch (err) {
            resendLink.classList.remove('d-none');
            resendInfo.classList.add('d-none');
            showError(otpError, extractError(err.message || 'Network error. Is the server running?'));
        }
    });

    function startResendTimer() {
        let seconds = 60;
        resendInfo.classList.remove('d-none');
        resendLink.classList.add('d-none');
        resendCountdown.textContent = seconds;
        resendInfo.innerHTML = `Resend code in <strong id="resendCountdown">${seconds}</strong>s`;

        clearInterval(resendTimer);
        resendTimer = setInterval(() => {
            seconds--;
            const countdownEl = document.getElementById('resendCountdown');
            if (countdownEl) countdownEl.textContent = seconds;

            if (seconds <= 0) {
                clearInterval(resendTimer);
                resendInfo.classList.add('d-none');
                resendLink.classList.remove('d-none');
            }
        }, 1000);
    }
});
