# Agent sign-in model

One-time setup that lets the agent sign in to Cloudflare and activate the
pending integrations **without** anyone handing passwords to the agent.
Each service needs exactly one human approval (the kind only you can click);
after that the agent works autonomously and no secret ever enters git.

Run it once from the repo root:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\setup-auth.ps1
```

## What needs you, once

| Service | Your one-time click | After that, agent can | Credential lives |
|---|---|---|---|
| Cloudflare (Wrangler) | Approve `wrangler login` in the browser, **or** paste an API token into the wizard | `wrangler deploy`, `secret put`, logs — no login prompts | OAuth session in `%APPDATA%\xdg.config\.wrangler\config\default.toml`, or the User-scope `CLOUDFLARE_API_TOKEN` env var |
| GoatCounter | Create the account + site at goatcounter.com and verify your email | Swap the counter code in `index.html`/`project.html`, probe the endpoint | Nothing secret needed — the code is a public subdomain |
| GitHub OAuth App | Create the app at github.com/settings/developers with callback `<worker>/callback?provider=github` | Decap `/admin/` login commits to `master` | Client ID/Secret stored **only** as Worker secrets (`wrangler secret put`) |
| GitHub Actions billing | Fix at github.com/settings/billing | CI runs on push (workflow already valid) | n/a |

The wizard walks these in order: fix token → sign in → GoatCounter code →
deploy worker → OAuth app → set `base_url` in `admin/config.yml` →
(optional) commit + push.

## Known broken state this fixes

- `CLOUDFLARE_API_TOKEN` (User scope) on this machine is **17 characters** —
  malformed (real tokens ≈40). Every Wrangler API call fails with
  `Invalid format for Authorization header [6111]`, and no stored Wrangler
  login exists, so the wizard clears the bad variable first, then logs in.
- `hexa-studio.goatcounter.com` is not registered (**400** on `/count`,
  identical to a nonexistent probe subdomain). Until the counter exists, the
  snippet is inert; the wizard swaps in your real code and drops the TODO.

## Verify afterwards

```powershell
npx wrangler whoami   # prints your account when signed in
```

- Open https://amr-karam.github.io/hexa-studio/admin/ after the push and
  click "Login with GitHub" — that is the real end-to-end check.
- GoatCounter dashboard should start recording page views.

## Rules

- Never commit `.env` with real values (already git-ignored; `.env.example`
  is the template) and never paste secrets into chat or CLI arguments —
  `wrangler secret put` prompts securely.
- Re-running the wizard is safe: signed-in state and existing config are
  detected and skipped.
- Revoke anytime: `wrangler logout`, delete the env var, or rotate the
  token / OAuth secret in the respective dashboard.
