// face_capture.js - Webcam Capture and Face Recognition API Logic

document.addEventListener('DOMContentLoaded', () => {
    const video = document.getElementById('webcamVideo');
    const canvas = document.getElementById('webcamCanvas');
    const registerBtn = document.getElementById('captureRegisterBtn');

    // Add new button dynamically for capture_only mode if it doesn't exist in HTML
    let captureOnlyBtn = document.getElementById('captureOnlyBtn');
    if (!captureOnlyBtn) {
        captureOnlyBtn = document.createElement('button');
        captureOnlyBtn.type = 'button';
        captureOnlyBtn.className = 'btn btn-info btn-medical px-4 py-2 d-none text-white';
        captureOnlyBtn.id = 'captureOnlyBtn';
        captureOnlyBtn.innerHTML = '<i class="bi bi-camera me-2"></i>Capture Frame';
        if (registerBtn && registerBtn.parentNode) {
            registerBtn.parentNode.appendChild(captureOnlyBtn);
        }
    }

    // Add button for multiple face detection
    let detectMultipleBtn = document.getElementById('detectMultipleBtn');
    if (!detectMultipleBtn) {
        detectMultipleBtn = document.createElement('button');
        detectMultipleBtn.type = 'button';
        detectMultipleBtn.className = 'btn btn-warning btn-medical px-4 py-2 d-none text-white';
        detectMultipleBtn.id = 'detectMultipleBtn';
        detectMultipleBtn.innerHTML = '<i class="bi bi-people me-2"></i>Detect Multiple Faces';
        if (registerBtn && registerBtn.parentNode) {
            registerBtn.parentNode.appendChild(detectMultipleBtn);
        }
    }

    const overlay = document.getElementById('webcamOverlay');
    const overlayText = document.getElementById('webcamOverlayText');
    const instructions = document.getElementById('webcamInstructions');
    const closeBtn = document.getElementById('closeWebcamBtn');

    let stream = null;
    let isModalActive = false;
    let currentMode = 'identify'; // 'identify', 'register', or 'capture_only'
    let autoIdentifyTimeout = null;
    let currentStudentId = null;
    let captureTargetInputId = null;
    let captureTargetStatusId = null;

    // Start Webcam
    const startWebcam = async () => {
        try {
            const requestedStream = await navigator.mediaDevices.getUserMedia({ video: { width: 640, height: 480 }, audio: false });
            if (!isModalActive) {
                requestedStream.getTracks().forEach(track => track.stop());
                return;
            }
            stream = requestedStream;
            video.srcObject = stream;
            video.play();
        } catch (err) {
            console.error("Error accessing webcam: ", err);
            if (window.showToast) {
                window.showToast("Could not access the webcam. Please ensure permissions are granted.", "error");
            } else {
                alert("Could not access the webcam. Please ensure permissions are granted.");
            }
        }
    };

    // Stop Webcam
    const stopWebcam = () => {
        isModalActive = false;
        if (autoIdentifyTimeout) {
            clearTimeout(autoIdentifyTimeout);
            autoIdentifyTimeout = null;
        }
        if (stream) {
            stream.getTracks().forEach(track => track.stop());
            video.srcObject = null;
            stream = null;
        }
        hideOverlay();
    };

    const showOverlay = (text) => {
        overlayText.textContent = text;
        overlay.classList.remove('d-none');
        if (registerBtn) registerBtn.disabled = true;
        if (captureOnlyBtn) captureOnlyBtn.disabled = true;
        if (detectMultipleBtn) detectMultipleBtn.disabled = true;
    };

    const hideOverlay = () => {
        overlay.classList.add('d-none');
        if (registerBtn) registerBtn.disabled = false;
        if (captureOnlyBtn) captureOnlyBtn.disabled = false;
        if (detectMultipleBtn) detectMultipleBtn.disabled = false;
    };

    // Capture Frame
    const captureFrame = () => {
        if (!video.videoWidth) return null;
        canvas.width = video.videoWidth;
        canvas.height = video.videoHeight;
        const ctx = canvas.getContext('2d');
        ctx.drawImage(video, 0, 0, canvas.width, canvas.height);
        // Return Base64 image
        return canvas.toDataURL('image/jpeg', 0.8);
    };

    // Helper to make Face API requests (supports makeApiRequest with CSRF/JWT refresh)
    const callFaceApi = async (endpoint, payload) => {
        const url = `${window.API_BASE_URL || '/api'}${endpoint}`;
        if (typeof makeApiRequest === 'function') {
            return await makeApiRequest(url, {
                method: 'POST',
                body: JSON.stringify(payload)
            });
        }
        const csrfToken = typeof getCookie === 'function' ? getCookie('csrftoken') : null;
        const headers = { 'Content-Type': 'application/json' };
        if (csrfToken) headers['X-CSRFToken'] = csrfToken;

        const response = await fetch(url, {
            method: 'POST',
            headers,
            credentials: 'include',
            body: JSON.stringify(payload)
        });
        const result = await response.json();
        if (!response.ok) {
            const err = new Error(result.error || result.detail || "Face recognition request failed");
            err.status = response.status;
            throw err;
        }
        return result;
    };

    // Auto-Identify Face (triggered automatically when identify mode is active)
    const autoIdentifyFace = async () => {
        const modalEl = document.getElementById('webcamModal');
        if (!isModalActive || !modalEl) {
            return;
        }

        const imageData = captureFrame();
        if (!imageData) {
            if (isModalActive && stream && stream.active) {
                autoIdentifyTimeout = setTimeout(autoIdentifyFace, 500);
            }
            return;
        }

        showOverlay("Identifying face...");

        try {
            const result = await callFaceApi('/face/identify/', { image: imageData });
            if (!isModalActive) return;

            stopWebcam();
            const modalInstance = bootstrap.Modal.getInstance(modalEl);
            if (modalInstance) modalInstance.hide();

            if (window.showToast) window.showToast(`Match found: ${result.student.name}`, "success");

            if (window.viewStudentDetails) {
                window.viewStudentDetails(result.student.student_id);
            }

        } catch (err) {
            console.error(err);
            hideOverlay();
            if (!isModalActive) return;

            const stopRetrying = err.status === 429 || err.status === 401;
            if (instructions) {
                instructions.textContent = stopRetrying
                    ? (err.message || 'Auto-scan paused. Please wait and reopen scanner.')
                    : `${err.message || 'No match yet.'} Hold steady to retry...`;
            }
            if (!stopRetrying && stream && stream.active) {
                autoIdentifyTimeout = setTimeout(autoIdentifyFace, 2500);
            }
        }
    };

    // Register Face
    if (registerBtn) {
        registerBtn.addEventListener('click', async () => {
            if (!currentStudentId) return;

            const imageData = captureFrame();
            if (!imageData) return;

            showOverlay("Registering face...");

            try {
                const result = await callFaceApi('/face/register/', {
                    student_id: currentStudentId,
                    image: imageData
                });

                // Success
                if (window.showToast) window.showToast("Face registered successfully", "success");

                stopWebcam();
                const modalEl = document.getElementById('webcamModal');
                const modalInstance = bootstrap.Modal.getInstance(modalEl);
                if (modalInstance) modalInstance.hide();

            } catch (err) {
                console.error(err);
                if (window.showToast) window.showToast(err.message, "error");
                hideOverlay();
            }
        });
    }

    // Capture Only Face (for forms)
    if (captureOnlyBtn) {
        captureOnlyBtn.addEventListener('click', () => {
            const imageData = captureFrame();
            if (!imageData) return;

            if (captureTargetInputId) {
                const targetInput = document.getElementById(captureTargetInputId);
                if (targetInput) targetInput.value = imageData;
            }
            if (captureTargetStatusId) {
                const targetStatus = document.getElementById(captureTargetStatusId);
                if (targetStatus) {
                    targetStatus.textContent = "Face captured and ready for submission.";
                    targetStatus.classList.remove('text-muted');
                    targetStatus.classList.add('text-success', 'fw-bold');
                }
            }

            stopWebcam();
            const modalEl = document.getElementById('webcamModal');
            const modalInstance = bootstrap.Modal.getInstance(modalEl);
            if (modalInstance) modalInstance.hide();

            if (window.showToast) window.showToast("Face captured temporarily. Will be saved on form submission.", "success");
        });
    }

    // Detect Multiple Faces
    if (detectMultipleBtn) {
        detectMultipleBtn.addEventListener('click', async () => {
            const imageData = captureFrame();
            if (!imageData) return;

            showOverlay("Detecting multiple faces...");

            try {
                const result = await callFaceApi('/face/detect-multiple/', { image: imageData });

                hideOverlay();

                // Display results
                if (result.total_faces === 0) {
                    if (window.showToast) window.showToast("No faces detected in the image.", "warning");
                    return;
                }

                // Create and show results modal
                showDetectionResults(result.faces, imageData);

                if (window.showToast) window.showToast(`Detected ${result.total_faces} face(s)!`, "success");

            } catch (err) {
                console.error(err);
                if (window.showToast) window.showToast(err.message, "error");
                hideOverlay();
            }
        });
    }

    // Function to display detection results
    function showDetectionResults(faces, imageData) {
        // Create a result table
        let resultsHTML = '<div style="max-height: 400px; overflow-y: auto;"><table class="table table-sm table-bordered">';
        resultsHTML += '<thead><tr><th>Face #</th><th>Confidence</th><th>Match</th><th>Details</th></tr></thead><tbody>';

        faces.forEach((face, idx) => {
            const confidence = (face.confidence * 100).toFixed(2);
            const matchText = face.match
                ? `${escapeHtml(face.match.name)} (${escapeHtml(face.match.status)})`
                : 'No match';
            const matchConfidence = face.match
                ? `Match Confidence: ${(face.match.confidence * 100).toFixed(2)}%`
                : '';

            resultsHTML += `<tr>
                <td><strong>#${face.id + 1}</strong></td>
                <td>${confidence}%</td>
                <td>${matchText}</td>
                <td>
                    <small>
                        BBox: (${face.bbox.x}, ${face.bbox.y})<br>
                        Size: ${face.bbox.width}x${face.bbox.height}<br>
                        ${matchConfidence}
                    </small>
                </td>
            </tr>`;
        });

        resultsHTML += '</tbody></table></div>';

        // Show in SweetAlert
        if (typeof Swal !== 'undefined') {
            Swal.fire({
                title: `Detected ${faces.length} Face(s)`,
                html: resultsHTML,
                icon: 'info',
                confirmButtonColor: '#0d6efd',
                confirmButtonText: 'Close',
                width: '700px'
            });
        } else {
            alert(`Detected ${faces.length} faces:\n${JSON.stringify(faces, null, 2)}`);
        }
    }

    // Bootstrap Modal Events
    const webcamModal = document.getElementById('webcamModal');
    if (webcamModal) {
        webcamModal.addEventListener('show.bs.modal', (e) => {
            // Determine mode from the button that triggered it
            const triggerBtn = e.relatedTarget;
            if (triggerBtn) {
                currentMode = triggerBtn.dataset.mode || 'identify';
                currentStudentId = triggerBtn.dataset.studentId || null;
                captureTargetInputId = triggerBtn.dataset.targetInput || null;
                captureTargetStatusId = triggerBtn.dataset.targetStatus || null;
            }

            if (currentMode === 'register') {
                if (captureOnlyBtn) captureOnlyBtn.classList.add('d-none');
                if (registerBtn) registerBtn.classList.remove('d-none');
                instructions.textContent = "Please center the student's face to register their biometric profile.";
            } else if (currentMode === 'capture_only') {
                if (registerBtn) registerBtn.classList.add('d-none');
                if (captureOnlyBtn) captureOnlyBtn.classList.remove('d-none');
                instructions.textContent = "Please center the student's face. The image will be saved when you submit the form.";
            } else {
                // Identify mode - auto-identify after camera stabilizes
                if (registerBtn) registerBtn.classList.add('d-none');
                if (captureOnlyBtn) captureOnlyBtn.classList.add('d-none');
                instructions.textContent = "Looking at camera to identify the student. Please ensure your face is visible and centered...";
            }
            isModalActive = true;
            startWebcam();

            // AUTO-IDENTIFY: Trigger identification after camera has stabilized (2 seconds)
            if (currentMode === 'identify') {
                autoIdentifyTimeout = setTimeout(autoIdentifyFace, 2000);
            }
        });

        webcamModal.addEventListener('hidden.bs.modal', () => {
            stopWebcam();
        });
    }

    // Attach close button explicitly to ensure webcam stops
    if (closeBtn) {
        closeBtn.addEventListener('click', stopWebcam);
    }

    // Auto attach listener to our new form button if it exists
    const btnCaptureDemographicFace = document.getElementById('btnCaptureDemographicFace');
    if (btnCaptureDemographicFace) {
        btnCaptureDemographicFace.dataset.bsToggle = "modal";
        btnCaptureDemographicFace.dataset.bsTarget = "#webcamModal";
        btnCaptureDemographicFace.dataset.mode = "capture_only";
        btnCaptureDemographicFace.dataset.targetInput = "face_image_input";
        btnCaptureDemographicFace.dataset.targetStatus = "face_capture_status";
    };
});