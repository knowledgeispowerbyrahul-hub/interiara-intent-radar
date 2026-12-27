# Interiara Intent Radar

Mobile-first Next.js demo for The Dubai Digital Guy. One annual membership: **AED 2,000**. No real payment, automated scraping, WhatsApp sending, or authentication is enabled.

## Run locally
Requires Node.js 20.19+ and npm. From the project folder:

```sh
npm install
npm run dev
```

Open http://localhost:3000. Routes: / (landing), /dashboard (customer), /admin (demo admin). In a separate terminal use `npm run build` and `npm run typecheck` to check the code. The standalone preview.html uses the same React UI and demo data, with hash navigation, no server; open it in Chrome. Local-storage demo settings persist in the browser. Use an example email and simulated payment reference only.

## Demo walkthrough
1. Explore the default active customer or request membership from the homepage.
2. Select a pending customer in the customer view; it cannot discover opportunities.
3. Admin > Customers > Manage: confirm simulated bank payment, choose Active, set search/delivery limits and expiry, assign categories, save.
4. Customer dashboard: select customer, run demo search, filter categories, save opportunities, open details, copy suggested DM, mark as contacted, preview WhatsApp report.
5. Wall-art demo is a historical source reference from the browser experiment. Other examples are synthetic with no fake external URLs. Ages and scores are simulated. No genuine current lead is promised.
6. All data is browser-local. Changing the demo role is intentionally unrestricted; never expose demo admin as a production admin.

## Supabase integration
`supabase/migrations/001_init.sql` includes a fixed annual package, memberships, categories, opportunity deliveries, search runs, reports, RLS, pending signup and transactional quota allocation. `supabase/server-client.ts.example` shows the server-side cookie adapter and verified user/admin checks. This schema and auth example are groundwork, not a live connection. Before production, run the migration on a new project, verify all policies and RPCs, implement actual sign-up/login, server session refresh, route guards, verified bank approval, and server-only ingestion of permitted data. Never trust browser role switches. Test quotas, expiry and RLS in staging. Store keys via environment variables; never expose service-role keys.

## Cloudflare Workers / OpenNext
Configuration files are included. After installing dependencies and validating OpenNext compatibility, run `npm run cf:build`, then `npm run cf:preview`. Use `npm run cf:deploy` only after authenticating to the intended Cloudflare account. No deployment has been performed. Connect radar.interiara.com when ready. Choose and validate an authorised ingestion method before enabling scheduled collection. Production WhatsApp requires customer opt-in, template approval and provider configuration; no messages are sent in demo.
