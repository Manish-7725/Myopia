document.addEventListener('DOMContentLoaded', function () {
    const loginForm = document.getElementById('login-form');
    if (!loginForm) return;

    if (window.Auth?.getStoredUserRole()) {
        if (window.Auth.redirectAuthenticatedUser()) {
            return;
        }
    }

    if (new URLSearchParams(window.location.search).get('reason') === 'idle' && typeof Swal !== 'undefined') {
        Swal.fire({
            icon: 'info',
            title: 'Session Timed Out',
            text: 'You were automatically logged out after 15 minutes of inactivity.',
            confirmButtonColor: '#0d9488',
            confirmButtonText: 'OK'
        });
    }

    loginForm.addEventListener('submit', async function (event) {
        event.preventDefault();

        const username = document.getElementById('username')?.value?.trim() || '';
        const password = document.getElementById('password')?.value || '';
        const submitButton = loginForm.querySelector('button[type="submit"]');

        if (!username || !password) {
            Swal.fire({
                icon: 'warning',
                title: 'Missing Fields',
                text: 'Please enter both username/email and password.',
                confirmButtonColor: '#0d6efd',
                confirmButtonText: 'OK'
            });
            return;
        }

        if (submitButton) {
            submitButton.disabled = true;
            submitButton.textContent = 'Signing In...';
        }

        try {
            const data = await makeApiRequest(`${API_BASE_URL}/login/`, {
                method: 'POST',
                skipAuth: true,
                skipAuthRefresh: true,
                body: JSON.stringify({
                    username,
                    password
                })
            });

            window.Auth.storeAuthSession({
                user: data.user,
                role: data.role || data.user?.role
            });
            window.IdleSessionManager?.resetActivity(true);

            const userRole = (data.role || data.user?.role) === 'admin' ? 'Admin' : 'User';

            Swal.fire({
                icon: 'success',
                title: 'Welcome!',
                html: `<p>Login successful as <strong>${userRole}</strong></p><p>Redirecting to ${userRole === 'Admin' ? 'Admin Dashboard' : 'User Dashboard'}...</p>`,
                confirmButtonColor: '#198754',
                confirmButtonText: 'OK',
                allowOutsideClick: false,
                allowEscapeKey: false,
                timer: 2000,
                timerProgressBar: true
            }).then(() => {
                window.location.href = userRole === 'Admin'
                    ? '/admin-dashboard/'
                    : '/user-dashboard/';
            });
        } catch (error) {
            let errorTitle = 'Login Failed';
            let errorMessage = error.message || 'An unexpected error occurred.';
            const lowerMsg = errorMessage.toLowerCase();

            // Check for specific error messages
            if (lowerMsg.includes('not verified') || lowerMsg.includes('verification')) {
                errorTitle = 'Email Not Verified';
                errorMessage = 'Your email has not been verified yet. Please check your inbox for the verification code, or sign up again to receive a new one.';
            } else if (lowerMsg.includes('inactive')) {
                errorTitle = 'Account Inactive';
                errorMessage = 'Your account is currently inactive. Please contact an administrator.';
            } else if (lowerMsg.includes('invalid username/email or password') || lowerMsg.includes('password')) {
                errorTitle = 'Invalid Credentials';
                errorMessage = 'The username/email or password you entered is incorrect. Please try again.';
            } else if (lowerMsg.includes('user') || lowerMsg.includes('not found')) {
                errorTitle = 'User Not Found';
                errorMessage = 'No account found with this username/email. Please check and try again.';
            }

            Swal.fire({
                icon: 'error',
                title: errorTitle,
                text: errorMessage,
                confirmButtonColor: '#dc3545',
                confirmButtonText: 'Try Again'
            });
        } finally {
            if (submitButton) {
                submitButton.disabled = false;
                submitButton.textContent = 'Sign In';
            }
        }
    });

    // --- FORGOT PASSWORD RECOVERY MODAL ---
    const fpModalEl = document.getElementById('forgotPasswordModal');
    if (fpModalEl) {
        const fpEmailForm = document.getElementById('fpEmailForm');
        const fpOtpForm = document.getElementById('fpOtpForm');
        const fpResetForm = document.getElementById('fpResetForm');
        const fpError = document.getElementById('fpError');
        const fpInfo = document.getElementById('fpInfo');
        const fpStepSubtitle = document.getElementById('fpStepSubtitle');

        const fpEmailInput = document.getElementById('fpEmail');
        const fpEmailDisplay = document.getElementById('fpEmailDisplay');
        const fpOtpInput = document.getElementById('fpOtp');
        const fpNewPasswordInput = document.getElementById('fpNewPassword');
        const fpConfirmPasswordInput = document.getElementById('fpConfirmPassword');

        const fpSendOtpBtn = document.getElementById('fpSendOtpBtn');
        const fpVerifyOtpBtn = document.getElementById('fpVerifyOtpBtn');
        const fpResetPasswordBtn = document.getElementById('fpResetPasswordBtn');
        const fpResendCountdownWrap = document.getElementById('fpResendCountdownWrap');
        const fpResendCountdown = document.getElementById('fpResendCountdown');
        const fpResendBtn = document.getElementById('fpResendBtn');
        const fpChangeEmailBtn = document.getElementById('fpChangeEmailBtn');
        const fpBackToOtpBtn = document.getElementById('fpBackToOtpBtn');

        let fpTargetEmail = '';
        let fpVerifiedOtp = '';
        let fpCountdownTimer = null;

        const setFpMessage = (el, msg) => {
            if (!el) return;
            if (!msg) {
                el.textContent = '';
                el.classList.add('d-none');
                return;
            }
            el.textContent = msg;
            el.classList.remove('d-none');
        };

        const clearFpMessages = () => {
            setFpMessage(fpError, '');
            setFpMessage(fpInfo, '');
        };

        const stopResendCountdown = () => {
            if (fpCountdownTimer) {
                clearInterval(fpCountdownTimer);
                fpCountdownTimer = null;
            }
        };

        const startResendCountdown = () => {
            stopResendCountdown();
            let remaining = 60;
            if (fpResendCountdown) fpResendCountdown.textContent = String(remaining);
            fpResendCountdownWrap?.classList.remove('d-none');
            fpResendBtn?.classList.add('d-none');

            fpCountdownTimer = setInterval(() => {
                remaining -= 1;
                if (fpResendCountdown) fpResendCountdown.textContent = String(remaining);
                if (remaining <= 0) {
                    stopResendCountdown();
                    fpResendCountdownWrap?.classList.add('d-none');
                    fpResendBtn?.classList.remove('d-none');
                }
            }, 1000);
        };

        const setFpStep = (step) => {
            clearFpMessages();
            fpEmailForm?.classList.toggle('d-none', step !== 1);
            fpOtpForm?.classList.toggle('d-none', step !== 2);
            fpResetForm?.classList.toggle('d-none', step !== 3);

            const subtitles = {
                1: 'Step 1 of 3 • Account Lookup',
                2: 'Step 2 of 3 • Verify 6-Digit Code',
                3: 'Step 3 of 3 • Set New Password'
            };
            if (fpStepSubtitle) fpStepSubtitle.textContent = subtitles[step] || '';

            if (step === 1) fpEmailInput?.focus();
            if (step === 2) fpOtpInput?.focus();
            if (step === 3) fpNewPasswordInput?.focus();
        };

        const withButtonLoading = async (btn, loadingText, task) => {
            const originalText = btn ? btn.textContent : '';
            if (btn) {
                btn.disabled = true;
                btn.textContent = loadingText;
            }
            try {
                return await task();
            } finally {
                if (btn) {
                    btn.disabled = false;
                    btn.textContent = originalText;
                }
            }
        };

        const postPublicJson = (path, payload) =>
            makeApiRequest(`${API_BASE_URL}${path}`, {
                method: 'POST',
                skipAuth: true,
                skipAuthRefresh: true,
                body: JSON.stringify(payload)
            });

        const requestResetOtp = async (email) => {
            const data = await postPublicJson('/password-reset/request-otp/', { email });
            fpTargetEmail = email;
            if (fpEmailDisplay) fpEmailDisplay.textContent = email;
            return data;
        };

        // Pre-fill email if the login input currently contains an email address
        fpModalEl.addEventListener('show.bs.modal', () => {
            setFpStep(1);
            stopResendCountdown();
            const loginValue = document.getElementById('username')?.value?.trim() || '';
            if (fpEmailInput && loginValue.includes('@') && !fpEmailInput.value) {
                fpEmailInput.value = loginValue;
            }
        });

        fpModalEl.addEventListener('hidden.bs.modal', () => {
            stopResendCountdown();
            clearFpMessages();
            fpTargetEmail = '';
            fpVerifiedOtp = '';
            fpEmailForm?.reset();
            fpOtpForm?.reset();
            fpResetForm?.reset();
            setFpStep(1);
        });

        // Numeric hygiene for 6-digit OTP input
        fpOtpInput?.addEventListener('input', () => {
            fpOtpInput.value = fpOtpInput.value.replace(/\D/g, '').slice(0, 6);
        });

        // Step 1: Request OTP
        fpEmailForm?.addEventListener('submit', async (event) => {
            event.preventDefault();
            clearFpMessages();
            const email = fpEmailInput?.value?.trim() || '';
            if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
                setFpMessage(fpError, 'Please enter a valid registered email address.');
                return;
            }

            await withButtonLoading(fpSendOtpBtn, 'Sending...', async () => {
                try {
                    const res = await requestResetOtp(email);
                    setFpStep(2);
                    setFpMessage(fpInfo, res.message || 'Verification code sent.');
                    startResendCountdown();
                } catch (err) {
                    setFpMessage(fpError, err.message || 'Could not send verification code.');
                }
            });
        });

        // Step 2: Verify OTP
        fpOtpForm?.addEventListener('submit', async (event) => {
            event.preventDefault();
            clearFpMessages();
            const otp = fpOtpInput?.value?.trim() || '';
            if (otp.length !== 6) {
                setFpMessage(fpError, 'Please enter the 6-digit verification code.');
                return;
            }

            await withButtonLoading(fpVerifyOtpBtn, 'Verifying...', async () => {
                try {
                    await postPublicJson('/password-reset/verify-otp/', {
                        email: fpTargetEmail,
                        otp
                    });
                    fpVerifiedOtp = otp;
                    setFpStep(3);
                } catch (err) {
                    setFpMessage(fpError, err.message || 'Verification failed.');
                }
            });
        });

        // Step 2b: Resend OTP
        fpResendBtn?.addEventListener('click', async (event) => {
            event.preventDefault();
            clearFpMessages();
            if (!fpTargetEmail) return;
            fpResendBtn.classList.add('d-none');

            try {
                const res = await requestResetOtp(fpTargetEmail);
                if (fpOtpInput) fpOtpInput.value = '';
                setFpMessage(fpInfo, res.message || 'A fresh verification code has been sent.');
                startResendCountdown();
            } catch (err) {
                fpResendBtn.classList.remove('d-none');
                setFpMessage(fpError, err.message || 'Could not resend code.');
            }
        });

        fpChangeEmailBtn?.addEventListener('click', () => {
            stopResendCountdown();
            setFpStep(1);
        });

        fpBackToOtpBtn?.addEventListener('click', () => {
            setFpStep(2);
        });

        // Step 3: Set New Password
        fpResetForm?.addEventListener('submit', async (event) => {
            event.preventDefault();
            clearFpMessages();
            const newPassword = fpNewPasswordInput?.value || '';
            const confirmPassword = fpConfirmPasswordInput?.value || '';

            if (newPassword.length < 8) {
                setFpMessage(fpError, 'New password must be at least 8 characters long.');
                return;
            }
            if (newPassword !== confirmPassword) {
                setFpMessage(fpError, 'Passwords do not match.');
                return;
            }

            await withButtonLoading(fpResetPasswordBtn, 'Updating...', async () => {
                try {
                    const res = await postPublicJson('/password-reset/verify/', {
                        email: fpTargetEmail,
                        otp: fpVerifiedOtp,
                        new_password: newPassword,
                        confirm_password: confirmPassword
                    });

                    const resetEmail = fpTargetEmail;
                    const modal = window.bootstrap?.Modal.getInstance(fpModalEl)
                        || window.bootstrap?.Modal.getOrCreateInstance(fpModalEl);
                    modal?.hide();

                    const usernameInput = document.getElementById('username');
                    const passwordInput = document.getElementById('password');
                    if (usernameInput && !usernameInput.value.trim()) {
                        usernameInput.value = resetEmail;
                    }
                    if (passwordInput) passwordInput.value = '';

                    Swal.fire({
                        icon: 'success',
                        title: 'Password Updated',
                        text: res.message || 'Your password has been reset. Please sign in with your new password.',
                        confirmButtonColor: '#0ea5e9',
                        confirmButtonText: 'Sign In'
                    });
                } catch (err) {
                    setFpMessage(fpError, err.message || 'Failed to update password.');
                }
            });
        });
    }
});
