# Signup and OTP Verification Flow

This document illustrates the complete end-to-end flow of the user signup process, from the Flutter application to the Django backend and the Email provider.

## Sequence Diagram

```mermaid
sequenceDiagram
    participant User
    participant FlutterApp as Flutter App
    participant DjangoBackend as Django Backend
    participant EmailProvider as Gmail SMTP

    User->>FlutterApp: Fill out Signup Form
    FlutterApp->>DjangoBackend: POST /api/signup/
    
    Note over DjangoBackend: Creates user with is_active=False
    DjangoBackend->>DjangoBackend: Generate 6-digit OTP
    DjangoBackend->>EmailProvider: Send email with OTP
    
    DjangoBackend-->>FlutterApp: 201 Created
    FlutterApp->>User: Redirect to OTP Screen
    
    EmailProvider-->>User: Receive email in inbox
    
    User->>FlutterApp: Enter 6-digit OTP
    FlutterApp->>DjangoBackend: POST /api/signup/verify-otp/
    
    Note over DjangoBackend: Marks email as verified and activates user
    DjangoBackend-->>FlutterApp: 200 OK
    FlutterApp->>User: Redirect to Login Screen
    
    User->>FlutterApp: Enter credentials
    FlutterApp->>DjangoBackend: POST /api/mobile/login/
    DjangoBackend-->>FlutterApp: Returns JWT Tokens
    FlutterApp->>User: Logged in (Home Screen)
```

## Special Cases

> [!TIP]
> **Resend OTP Flow**: If the user doesn't receive the email, they can wait 60 seconds and click "Resend". The Flutter app calls `POST /api/signup/resend-otp/`, the backend invalidates the old OTP, generates a new one, and sends another email.

> [!NOTE]
> **Login Intercept**: If the user closes the app before entering the OTP, their account remains inactive. The next time they try to log in with correct credentials, the backend will return a `403` status with a `needs_verification: true` flag. The Flutter app catches this and immediately redirects them back to the OTP screen!
