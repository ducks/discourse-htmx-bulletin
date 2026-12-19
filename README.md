# htmxBulletin

A standalone, early-2000s forum skin for [headless Discourse](https://github.com/ducks/discourse-headless/tree/headless). Sinatra renders ERB, HTMX boosts navigation and updates likes in place. Plain HTML forms work without scripts.

## Run locally

Start a Discourse instance with the headless branch's 2026-08-31 API. The default is the local dv demo on port 3063.

```sh
nix-shell
make setup
make run
```

Open http://127.0.0.1:4567. To use another forum, set FORUM to its origin before starting the server. This should be reachable by browsers too, for images. Use a local Discourse login. No admin key or application database is required.

## Hosting

This is a Ruby app. Run Puma behind an HTTPS reverse proxy, serve it at the site root, and configure a persistent random SESSION_SECRET of at least 64 bytes and RACK_ENV=production. The default development key changes on restart. The encrypted browser session contains Discourse cookies and a small read history. HTMX is served locally. Use a trusted Discourse origin. This prototype has only been exercised against the local demo.

## Behavior

- Versioned sessions, topic summaries, discussions, posts and likes use JSON:API. Search, statistics and author details use existing Discourse JSON routes. Author information is fetched per distinct author per page. Signatures appear only when provided by the profile.
- The index samples the latest 50 visible threads. Folder markers use the last 24 threads read in this browser session. Page links follow Discourse cursors.
- Who's Online counts visits to this Ruby process in the past 15 minutes. Refresh to see new replies. Local password login only.
- Quote and Multi-Quote include plain text excerpts from the selected posts. Moderation and rate limits apply.

## Verify

Run `make lint`. With the app running and a populated public forum, install a Playwright browser with `npx playwright install chromium` or set CHROMIUM to an installed executable. Run `make test` to browse the desktop HTMX and mobile HTML interfaces. Set SCREENSHOTS=1 for local PNGs.

Only on a disposable demo with an Outdoors category, run `WRITE_TEST=1 node test/forum.cjs < /path/to/account.json` with a private JSON object containing login and password. This posts a real quoted reply and topic, and toggles a like if available.
