# Signup and OTP Verification Flow

This document illustrates the complete end-to-end flow of the user signup process, from the client application to the Django backend and the Email provider.

## Sequence Diagram

```mermaid
sequenceDiagram
    participant User
    participant ClientApp as Client App
    participant DjangoBackend as Django Backend
    participant EmailProvider as Gmail SMTP

    User->>ClientApp: Fill out Signup Form
    ClientApp->>DjangoBackend: POST /api/signup/
    
    Note over DjangoBackend: Creates user with is_active=False
    DjangoBackend->>DjangoBackend: Generate 6-digit OTP
    DjangoBackend->>EmailProvider: Send email with OTP
    
    DjangoBackend-->>ClientApp: 201 Created
    ClientApp->>User: Redirect to OTP Screen
    
    EmailProvider-->>User: Receive email in inbox
    
    User->>ClientApp: Enter 6-digit OTP
    ClientApp->>DjangoBackend: POST /api/signup/verify-otp/
    
    Note over DjangoBackend: Marks email as verified and activates user
    DjangoBackend-->>ClientApp: 200 OK
    ClientApp->>User: Redirect to Login Screen
    
    User->>ClientApp: Enter credentials
    ClientApp->>DjangoBackend: POST /api/login/
    DjangoBackend-->>ClientApp: Returns Auth Session / JWT Tokens
    ClientApp->>User: Logged in (Home / Dashboard)
```

## Special Cases

> [!TIP]
> **Resend OTP Flow**: If the user doesn't receive the email, they can wait 60 seconds and click "Resend". The client app calls `POST /api/signup/resend-otp/`, the backend invalidates the old OTP, generates a new one, and sends another email.

> [!NOTE]
> **Login Intercept**: If the user closes the app before entering the OTP, their account remains inactive. The next time they try to log in with correct credentials, the backend will return a `403` status with a `needs_verification: true` flag. The client app catches this and immediately redirects them back to the OTP screen!
