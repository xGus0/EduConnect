# Supabase email templates: EduConnect

These HTML files are drafts for Supabase Dashboard → Authentication → Email Templates:

- `reset-password.html`: Password Reset template; keep `{{ .ConfirmationURL }}`.
- `confirm-signup.html`: Confirm signup template; keep `{{ .ConfirmationURL }}`.

These files do not configure a sender or deploy themselves. Supabase Auth emails are sent through the project's configured SMTP provider. Resend's API key (`RESEND_KEY`) is not an SMTP password and must not be used directly by Flutter. To send Auth recovery and confirmation mail via Resend, configure a verified Resend domain and Supabase Custom SMTP in the dashboard. The auth SMTP hostname/port/username/password details depend on the SMTP credentials Resend provides; store them as provider secrets, not in this repository.

An alternative is a Supabase Edge Function for selected transactional mail, but account recovery should continue through Supabase Auth's `resetPasswordForEmail` to preserve token validation, expiry and anti-enumeration behavior. Do not send user-supplied reset links through a public custom email endpoint.
