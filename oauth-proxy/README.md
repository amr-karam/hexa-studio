# Decap CMS OAuth proxy for HEXA Studio

GitHub Pages cannot run the OAuth handshake Decap's GitHub backend needs, so
`/admin/` logins go through this small Cloudflare Worker. It implements the
two endpoints Decap expects: `/auth` and `/callback`.

> **Fast path:** run `powershell -ExecutionPolicy Bypass -File scripts\setup-auth.ps1`
> from the repo root — it fixes the token, signs in to Cloudflare, deploys this
> Worker, and sets `base_url`. Manual steps below remain the reference. Model: `docs/agent-auth.md`.

## One-time setup (manual)

1. **Create a GitHub OAuth App** at
   <https://github.com/settings/developers> → New OAuth App:
   - Application name: `HEXA Studio Decap CMS`
   - Homepage URL: `https://amr-karam.github.io/hexa-studio/`
   - Authorization callback URL: `https://<your-worker-subdomain>/callback?provider=github`
     (use the exact Worker URL from step 2 — deploy first with a placeholder
     callback, or deploy, copy the `*.workers.dev` URL, then create the app)

2. **Deploy the Worker** (free tier is enough):

   ```bash
   cd oauth-proxy
   npx wrangler login
   npx wrangler secret put GITHUB_OAUTH_ID
   npx wrangler secret put GITHUB_OAUTH_SECRET
   npx wrangler deploy
   ```

3. **Point Decap at it** in `admin/config.yml`:

   ```yaml
   backend:
     name: github
     repo: amr-karam/hexa-studio
     branch: master
     base_url: https://hexa-studio-decap-oauth.<subdomain>.workers.dev
   ```

   Commit and push; GitHub Pages rebuilds `/admin/` with the new config.

4. Open <https://amr-karam.github.io/hexa-studio/admin/>, click
   “Login with GitHub”, authorize the app. Decap commits land on `master`
   as the authorizing user.

## Notes

- Secrets live only in Cloudflare (`wrangler secret`) — never in this repo.
- The repo is public, so the app requests `public_repo,user` scope
  (`GITHUB_REPO_PRIVATE = "0"` in `wrangler.toml`).
- Handshake format follows Decap's documented proxy endpoints and the
  `sterlingwes/decap-proxy` Cloudflare Worker template.
