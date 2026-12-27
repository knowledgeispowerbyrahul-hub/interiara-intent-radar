# Interiara Intent Radar

Mobile-first Next.js app for The Dubai Digital Guy. One annual membership: **AED 2,000**. Supabase authentication and membership data are integrated; payment approval is manual. No automatic scraping, payment processing, or WhatsApp sending is enabled.

## Run locally
Requires Node.js 22+ (Node 20.19 works for the current build but Supabase deprecates it) and npm. From the project folder:

```sh
npm install
npm run dev
```

Open http://localhost:3000. Routes: / (landing), /login (real authentication), /dashboard (authenticated member), /admin (verified admin), /demo/dashboard and /demo/admin (local sample data). Set `.env.local` from `.env.example` using the URL and publishable key from the intended Supabase project. In a separate terminal use `npm run build` and `npm run typecheck` to check the code. The standalone preview.html uses the same React UI and demo data, with hash navigation, no server; open it in Chrome. Local-storage demo settings persist in the browser. Use an example email and simulated payment reference only.

## Demo walkthrough
1. Explore the default active customer or request membership from the homepage.
2. Select a pending customer in the customer view; it cannot discover opportunities.
3. Admin > Customers > Manage: confirm simulated bank payment, choose Active, set search/delivery limits and expiry, assign categories, save.
4. Customer dashboard: select customer, run demo search, filter categories, save opportunities, open details, copy suggested DM, mark as contacted, preview WhatsApp report.
5. Wall-art demo is a historical source reference from the browser experiment. Other examples are synthetic with no fake external URLs. Ages and scores are simulated. No genuine current lead is promised.
6. All data is browser-local. Changing the demo role is intentionally unrestricted; never expose demo admin as a production admin.

## Supabase integration
`supabase/migrations/001_init.sql` includes a fixed annual package, memberships, categories, opportunity deliveries, search runs, reports, RLS, pending signup and transactional quota allocation. `supabase/server-client.ts.example` shows the server-side cookie adapter and verified user/admin checks. Migrations 001–003 define the current database; 003 adds an atomic admin update of membership and assigned categories. The real routes use Supabase sessions, server route guards and RLS. Apply migrations to new projects in sequence; do not reapply initial tables to an existing project. Set the Auth Site URL and allowed callback URL to the final HTTPS domain before launch; configure production email delivery. The owner must register and explicitly provision a trusted admin role using app_metadata, never user_metadata. Test signed-in customer and admin journeys before accepting payments. No authorised lead ingestion has been configured. Store keys in environment variables; never expose service-role keys.

## Cloudflare Workers / OpenNext
Configuration files are included. After installing dependencies and validating OpenNext compatibility, run `npm run cf:build`, then `npm run cf:preview`. Use `npm run cf:deploy` only after authenticating to the intended Cloudflare account. No deployment has been performed. Connect radar.interiara.com when ready. Choose and validate an authorised ingestion method before enabling scheduled collection. Production WhatsApp requires customer opt-in, template approval and provider configuration; no messages are sent in demo.

## Admin Instagram integration

Migration `004_instagram_discovery.sql` creates five admin-owned tables for encrypted connections, scan runs, reviewed Reels, candidate comments and daily Dubai-date reports. All are RLS-protected. The real admin page is `/admin/instagram`; `/demo/admin/instagram` remains a clearly labelled simulation.

The real connection is Meta Instagram API with Unified Login, not a password form. Configure a Meta app with Facebook Login for Business and an Instagram-compatible configuration using `instagram_basic` and `instagram_manage_comments`, using the exact deployed HTTPS `/admin/instagram/callback` URL. Put `INSTAGRAM_APP_ID`, `INSTAGRAM_CONFIG_ID`, `INSTAGRAM_APP_SECRET`, `INSTAGRAM_REDIRECT_URI`, and a securely generated 32-byte base64 `INSTAGRAM_TOKEN_KEY` in server runtime bindings (secrets for sensitive values). Do not publish them or put them in client-side environment variables. Tokens are encrypted with AES-GCM and bound to the authenticated admin. The admin must authorize exactly one Instagram professional account via Meta’s official dialog. The configured 60-day token must be reconnected before expiry; this app does not silently request broader business_management scope for refresh. Meta app review and actual account authorization must be completed before live testing. The application never captures Instagram passwords or session cookies.

The scan can review up to 100 Reels from the connected professional account, paginating in small bounded batches, and records actual comment text, publication dates, and the Meta-returned Reel permalink. Candidates are deduplicated; they remain pending until an admin verifies Dubai relevance, category and freshness. If no exact comment permalink is supplied by the API, show the comment text and original Reel, not a manufactured link. The approved lead pipeline only accepts fresh records. Daily reports are persisted as each scan batch completes. This does not provide a general search across arbitrary third-party Reels or guarantee 10 leads; Meta's managed-account API limits that access. Verify the connected-account sign-in, live scan, token refresh, and approval flow before using production with paying customers. [Meta login documentation](https://developers.facebook.com/documentation/instagram-platform/instagram-api-with-instagram-login/business-login).

### Owner-only official Meta tester connection
For development testing only, Meta's official dashboard can issue a test access token after the professional account accepts its tester invitation. Set the token, authorized Radar admin user ID and exact Instagram account ID as server-only runtime secrets (`INSTAGRAM_TEST_ACCESS_TOKEN`, `INSTAGRAM_TEST_OWNER_ID`, `INSTAGRAM_TEST_ACCOUNT_ID`). Only that admin can import the verified token; credentials never enter the client bundle. The server verifies app identity, scopes, business, selected account and a media request before encrypting the token in the existing connection table. This is not a replacement for Meta App Review or permission to access arbitrary third-party comments. Remove the temporary runtime configuration when testing is complete.

### External discovery by business category and emirate
Migration `006_external_discovery.sql` adds requested categories, all seven UAE emirates, a verified business-source directory, isolated demo businesses, external discovery runs, review queues, candidates and daily reports. Use `/admin/discovery` to select a customer's assigned category and emirate, or create the isolated Dubai Interior Studio demo business. The connected Instagram account supplies an API credential, not the target account. The official Business Discovery endpoint requests third-party public profile/media metadata and Reel permalinks only; reported `comments_count` is never treated as reviewed comments. Optional hashtag search requires Meta's Instagram Public Content Access App Review. Source-assisted review records only genuinely observed comments with verified project location, freshness and intent; no arbitrary third-party comments are fetched and no fabricated data is produced. A licensed/approved comment data provider is still required for unattended external comment discovery. Approved live candidates are delivered only to active paid members matching category and emirate within daily quotas; demo approvals are isolated.
