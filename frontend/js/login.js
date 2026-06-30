document.addEventListener('DOMContentLoaded', function () {
    const loginForm = document.getElementById('login-form');
    if (!loginForm) return;

    if (window.Auth?.getStoredUserRole()) {
        if (window.Auth.redirectAuthenticatedUser()) {
            return;
        }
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

            // Check for specific error messages
            if (errorMessage.includes('password does not match') || errorMessage.includes('password')) {
                errorTitle = 'Invalid Credentials';
                errorMessage = 'The password you entered is incorrect. Please try again.';
            } else if (errorMessage.includes('user') || errorMessage.includes('Admin not found')) {
                errorTitle = 'User Not Found';
                errorMessage = 'No account found with this username/email. Please check and try again.';
            } else if (errorMessage.includes('inactive')) {
                errorTitle = 'Email Not Verified';
                errorMessage = 'Your email has not been verified yet. Please check your inbox for the verification code, or sign up again to receive a new one.';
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
});
