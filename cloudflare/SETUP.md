# Setting up the feedback receiver (Cloudflare, free plan)

GitHub Pages can only serve the game. This small Cloudflare Worker receives the anonymous records and keeps them in a database. It is separate from the perc trache one, so the two sets of results never mix.

If a menu name has changed, look for the nearest match.

## 1. Database
1. At dash.cloudflare.com, go to **Storage & databases > D1 SQL database > Create database**.
2. Name it `ultrasound-feedback`, and set the data location or jurisdiction to **EU**. This cannot be changed later.
3. Open its **Console** tab, paste in all of `schema.sql`, and run it.

## 2. Worker
1. Go to **Workers & Pages > Create > Worker**, start from "Hello World", name it `ultrasound-feedback`, and deploy.
2. Choose **Edit code**, delete the sample, paste in all of `worker.js`, and deploy.

## 3. Settings of the Worker
1. **Bindings > Add > D1 database:** variable name `DB`, database `ultrasound-feedback`.
2. **Variables and Secrets > Add, type Text:** `ALLOWED_ORIGIN` = `https://anaes-icu-sim-games.github.io` (no slash at the end).
3. **Variables and Secrets > Add, type Secret:** `EXPORT_TOKEN` = a new long random password, 20 or more letters and numbers only. Keep it safe, and never put it in this repository.
4. **Observability:** turn Workers Logs off.
5. Deploy again if it asks.

## 4. Check
- Open the Worker's address with `/health` on the end. It should show `{"ok":true}`.
- The address must match the one in `docs/feedback_config.json`. If it does not, edit that file. Nothing needs to be exported again.

## 5. Download the results
Put the Worker's address in place of `ADDRESS` and your password in place of `TOKEN`:

- `ADDRESS/api/export/pre.csv?token=TOKEN`: the questions at the start
- `ADDRESS/api/export/activity.csv?token=TOKEN`: what was used, with final game scores
- `ADDRESS/api/export/post.csv?token=TOKEN`: the feedback

`session_code` links one person's rows across the three files. `level` is on every row (novice: less than 6 months' experience; intermediate: 6 months or more, mostly supervised; experienced: regular unsupervised UGRA), so `activity.csv` alone can compare groups. Keep these links private: anyone with one can download the results. If one leaks, change `EXPORT_TOKEN`.

## Good to know
- `nerve_entries` counts the times the needle was pushed up to the nerve. From version 0.14.0 it is stopped there and never goes in.
- `completed` is false when someone left part way. Closing the browser tab in the middle of a lesson leaves no row for that lesson.
- Records that cannot be sent wait on the person's device until their next visit.
- One person on two devices gets two codes. Clearing browser data also gives a new code.
- The Worker does not read or store IP addresses. Cloudflare and GitHub see them while passing requests on, as any host does.
- Someone determined could post made-up records, so look out for odd bursts.
