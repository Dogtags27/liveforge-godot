# Making Patch Day playable online

Two paths. **A** gets human players in about 15 minutes, using this laptop as the server, and suits the hackathon weekend. **B** is the durable setup.

## A. This weekend: laptop + tunnel + itch.io (free, no server)

| Step | Command or action | Notes |
|---|---|---|
| 1. Stack up | `cd stack; docker compose up -d` | Already running on this machine |
| 2. Public SDK edge | `powershell -ExecutionPolicy Bypass -File tools\public_edge.ps1` | A Cloudflare quick tunnel to the SDK-only edge (identities, flags, events). The dashboard and Admin API return 404. It downloads `cloudflared` from Cloudflare's GitHub releases on first run |
| 3. Web build | `powershell -ExecutionPolicy Bypass -File tools\export_web.ps1` | Bakes in the tunnel URL and the Development client key (public by design; never the admin key). Output: `build/liveforge-web.zip` |
| 4. Host it | itch.io: new project → HTML5 → upload the zip → viewport 1280 × 720 → "SharedArrayBuffer support" **off** (the build has no threads). Or GitHub Pages: say the word and the agent publishes `build/web` with `gh` | itch.io needs your account |
| 5. Smoke-test in a browser | Play room 1. Change `room_tuning` in the dashboard while you're in room 2 or later, and a patch note should appear | Only a person with a browser can check this |
| 6. Share | Post the link in the hackathon Discord | Players are tagged `cohort=human`: the directional Track 1 cohort |

**Phones (the web build plays in landscape)**
- **itch.io:** in the project's embed options, tick *Mobile friendly*, set the orientation to *Landscape*, and enable the *Fullscreen button*.
- **GitHub Pages or your own domain:** the build is an installable web app (full screen, landscape). Android Chrome offers to install it.
- **iPhone:** Safari has no full-screen API on iPhones. Players use Share → Add to Home Screen, which opens it full screen; the game shows this tip itself.
- **Check it on a real phone once:**
  - Turn the phone upright: "Turn your phone sideways" should appear and the game should pause.
  - Try the stick and DASH together, and pause → Resume (3-2-1).

**What to know about path A**
- **Uptime:** the laptop and the tunnel must stay on.
- **URL changes:** a restarted tunnel gets a new URL, so re-run steps 3 and 4.
- **Experiment:** players land in Development, where the Track 1 experiment is still running. Record the video and press **Ship winner → Keep control** only after the human cohort has played, because `complete` ends enrolment.
- **Rollout:** a fresh bootstrap gives half of the players rooms 2–4 (`new_rooms_rollout` at 50%). The public demo runs it at 100%, so every player gets the new rooms, and the Live Ops dashboard's Reset returns it to 100%. Change it in the dashboard; no rebuild is needed.

## B. Durable: a small server + a domain

1. **Server and DNS.** Any VPS with 2 vCPU and 4 GB RAM, running Docker. Point a DNS record such as `flags.example.com` at it and open port 443.
2. **Deploy.** On the server, `git clone` the repo, then `cd stack`, `cp .env.example .env`, and set:
   - strong `ADMIN_PASSWORD` and database secrets;
   - `LIVEFORGE_DOMAIN=flags.example.com`;
   - `LIVEFORGE_HTTPS_PORT=443`.
3. **Start it.** Run `docker compose up -d`. Caddy gets a Let's Encrypt certificate, and the bootstrap seeds everything.
4. **Close sign-up.** Once the bootstrap is done, set `PREVENT_SIGNUP=true` and run `docker compose up -d` again.
5. **Harden the server** (recommended):
   - Expose only the SDK paths publicly, as the `:8090` edge does today, and reach the dashboard over an SSH tunnel or an IP allow-list.
   - Back up Postgres nightly (`pg_dump`).
   - Add an uptime check on `/health`.
6. **Point the build at it.** Run `tools\export_web.ps1 -ApiUrl https://flags.example.com/api/v1/ -Environment Production`, then host it as in step A4. Use Production for real players, and re-create experiments there.
7. **Optional: publish the addon** on the Godot Asset Library (needs an account).

## Needs you

- **Path A:** run step 2 (opening a public tunnel needs your approval), and do step 4 on itch.io, or approve GitHub Pages.
- **Path B:** a server and a domain (an account and a small monthly cost).
