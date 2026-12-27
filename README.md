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
