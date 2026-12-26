# Portfolio deployment and Supabase setup

This project is a static website for GitHub Pages. Supabase provides Auth, the portfolio database, and Edge Functions for administrator verification and the public contact form.

## 1. Check the public configuration

Open `config.js`. It currently contains the Supabase project URL, its publishable key, the administrator email, the administrator Auth user ID, and the GitHub Pages site URL.

- The publishable key is allowed in browser code when Row Level Security is enabled.
- Never paste a Supabase `secret` / `service_role` key into `config.js`, `index.html`, `admin.html`, or any other public file.
- In Supabase Dashboard > Authentication > Users, confirm the administrator user's email and ID. The current files use `riazbalochr678@gmail.com` and `52b8c517-90c7-414b-9a2e-ed16312c46ea`. If your actual Auth user ID differs, update it in `config.js`, `setup.sql`, and the Edge Function secrets in step 4.

## 2. Create or confirm the administrator account

In Supabase Dashboard > Authentication > Users, make sure the administrator account exists and has a password set. Do not enable public sign-ups for this portfolio. Only the preconfigured administrator email is accepted by the login page, and the Edge Function verifies both the Auth user ID and email.

## 3. Create/update the database tables, policies, and image bucket

Open Supabase Dashboard > SQL Editor, paste the contents of `setup.sql`, and run it. The script keeps the existing `portfolio` table data, refreshes its policies, creates the server-only `admin_login_challenges` table, and configures the `portfolio-images` Storage bucket and its policies.

The portfolio content table is public-read so visitors can see your portfolio. Only the configured administrator with both a valid password session and a verified email challenge can insert or update it. The challenge and contact rate-limit tables have no browser access; only Edge Functions use the server key.

The `portfolio-images` bucket is public for image delivery. Only the configured administrator with the same verified session can upload or update objects; public users do not receive permission to list, upload, update, or delete files. The bucket accepts JPEG, PNG, and WebP files up to 10 MB.

## 4. Configure email and Edge Function secrets

Create a Resend API key with sending permission and verify a domain in Resend. Set `EMAIL_FROM` to an address on that verified domain, for example `Portfolio Admin <no-reply@yourdomain.com>`. Resend may reject messages from an unverified sender domain.

In Supabase Dashboard > Edge Functions > Secrets, add these secrets:

| Name | Value |
|---|---|
| `ADMIN_EMAIL` | `riazbalochr678@gmail.com` |
| `ADMIN_USER_ID` | `52b8c517-90c7-414b-9a2e-ed16312c46ea` |
| `SITE_URL` | `https://riazwahid.github.io/Riaz-Ahmad-Protfolio` |
| `RESEND_API_KEY` | Your Resend sending API key |
| `EMAIL_FROM` | `Portfolio Admin <no-reply@your-verified-domain.com>` |

The public contact form uses the same Resend API key and verified `EMAIL_FROM` sender. It sends submissions to `riazbalochr@gmail.com`; visitors' email addresses are included as reply-to addresses. The endpoint validates submissions, uses a hidden spam-trap field, and limits each IP to five messages per hour.

Do not add the Resend API key or Supabase secret key to GitHub. Supabase automatically provides its server-side secret key to Edge Functions; the function source supports both the current `SUPABASE_SECRET_KEYS` variable and the legacy `SUPABASE_SERVICE_ROLE_KEY` variable.

## 5. Deploy the Edge Functions

From the extracted project folder (the folder containing `supabase/config.toml`), use the Supabase CLI:

```bash
supabase login
supabase link --project-ref pppprfudwymcmpyoktjs
supabase functions deploy send-admin-verification
supabase functions deploy verify-admin-login
supabase functions deploy send-contact-message
```

`supabase/config.toml` requires a valid Supabase user JWT for both administrator functions. The contact function accepts public submissions and uses server-side validation and rate limiting; it never accepts a recipient address from the browser.

## 6. Set the Supabase Auth site URL

Open Supabase Dashboard > Authentication > URL Configuration:

- Set **Site URL** to `https://riazwahid.github.io/Riaz-Ahmad-Protfolio`.
- The custom admin email verification flow is handled by the Edge Functions and does not use a Supabase Auth magic link or redirect URL.
- If you later add password recovery, add its `reset-password.html` page to the allowed redirect URLs.

## 7. Publish on GitHub Pages

Upload all files and folders from the project directly to the root of `RiazWahid/Riaz-Ahmad-Protfolio` (do not upload them inside another `Portfolio/` folder). The repository root should contain at least:

- `index.html`
- `admin.html`
- `verify.html`
- `config.js`
- `setup.sql`

Also upload the `supabase/` folder and this README so you have the Edge Function source with the project. In GitHub, open repository Settings > Pages and configure deployment from the `main` branch and `/ (root)`.

Your public site should then be `https://riazwahid.github.io/Riaz-Ahmad-Protfolio/`.

## Image storage and migration

The admin panel resizes selected images to at most 1600 pixels on the longest edge and compresses them to WebP when the browser supports it (PNG/JPEG fallback otherwise) before uploading. The database stores public Storage URLs rather than new Base64 data. Profile, skill images/logos, project images, and optional certificate images use the `portfolio-images` bucket. Newly uploaded objects use unique paths and are cached for one year.

Existing Base64 images remain available until the administrator successfully saves portfolio data after applying the updated `setup.sql`. On that save, legacy images are copied to Storage and the database row is updated to use the new URLs. This process does not delete database records or existing Storage objects. If an upload fails, the portfolio row is not saved with a partial migration; fix the bucket/policy issue and retry.

The public page reads an IndexedDB cache immediately when available and refreshes it from Supabase in the background on every visit. A cached copy older than 24 hours is not shown. If no published record is available, the page displays an explicit status instead of sample content.

The public page uses the read-only PostgREST endpoint with the existing publishable key and requests only the portfolio `data` column; the Supabase JavaScript SDK remains on the admin and verification pages. Portfolio content is not hardcoded into `index.html`, so admin edits are sourced from Supabase rather than an unsynchronized static copy.

## 8. Test the full login flow

1. Open the public GitHub Pages URL.
2. Click the profile icon. It should open `admin.html`.
3. Enter the administrator password.
4. The page should report that a verification email was sent.
5. Open the email and click **Verify & Open Admin Panel**.
6. The browser opens `verify.html`, where the Edge Function verifies the one-time token against the same password-authenticated browser session.
7. The browser opens `admin.html`. The admin page checks the verified session with Supabase before displaying the workspace.
8. Try changing a small portfolio field and confirm it appears on the public page after refresh.

The verification token expires after 10 minutes and is single-use. After successful verification, that exact administrator session can edit the portfolio for 12 hours. If the link expires, return to the login page and repeat the password step. Open the email link in the same browser where you entered the password; if the email app opens a different browser, copy the link into the original browser.

## Current limitation

The existing **Forgot password?** link displays a notice. A password-reset email page is not included; reset the admin password from Supabase Dashboard > Authentication > Users.

## Troubleshooting

- **Email not received:** inspect the `send-admin-verification` Edge Function logs and Resend logs. Check `RESEND_API_KEY`, `EMAIL_FROM`, and that the sender domain is verified.
- **`Failed to send a request to the Edge Function`:** confirm both functions are deployed, check the function names, and confirm `send-admin-verification` remains configured with JWT verification enabled.
- **Admin panel stays on login:** confirm the `ADMIN_USER_ID` matches the actual Supabase Auth user ID, open the verification link in the same browser as the password step, and check the `verify-admin-login` and `send-admin-verification` logs.
- **Portfolio content cannot be saved:** rerun `setup.sql` and confirm the admin Auth user ID in the SQL policy is correct.
