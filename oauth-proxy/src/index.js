// HEXA Studio Decap CMS OAuth proxy (Cloudflare Worker).
// Implements the handshake Decap's GitHub backend expects:
//   GET /auth?provider=github     -> 301 to GitHub's authorize URL
//   GET /callback?provider=github -> exchanges code for a token, then
//                                    postMessages it to the Decap opener.
// Secrets (GITHUB_OAUTH_ID / GITHUB_OAUTH_SECRET) are Worker secrets,
// set with `wrangler secret put` — never commit them.

const GITHUB_HOST = 'https://github.com';

function randomHex(bytes) {
  const buf = new Uint8Array(bytes);
  crypto.getRandomValues(buf);
  return Array.from(buf)
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

function redirectUri(url) {
  return `https://${url.hostname}/callback?provider=github`;
}

function handleAuth(url, env) {
  if (url.searchParams.get('provider') !== 'github') {
    return new Response('Invalid provider', { status: 400 });
  }
  const isPrivate = env.GITHUB_REPO_PRIVATE === '1';
  const params = new URLSearchParams({
    response_type: 'code',
    client_id: env.GITHUB_OAUTH_ID,
    redirect_uri: redirectUri(url),
    scope: isPrivate ? 'repo,user' : 'public_repo,user',
    state: randomHex(4),
  });
  return new Response(null, {
    status: 302,
    headers: { location: `${GITHUB_HOST}/login/oauth/authorize?${params}` },
  });
}

async function handleCallback(url, env) {
  if (url.searchParams.get('provider') !== 'github') {
    return new Response('Invalid provider', { status: 400 });
  }
  const code = url.searchParams.get('code');
  if (!code) {
    return new Response('Missing code', { status: 400 });
  }
  const res = await fetch(`${GITHUB_HOST}/login/oauth/access_token`, {
    method: 'POST',
    headers: { Accept: 'application/json', 'Content-Type': 'application/json' },
    body: JSON.stringify({
      client_id: env.GITHUB_OAUTH_ID,
      client_secret: env.GITHUB_OAUTH_SECRET,
      code,
      redirect_uri: redirectUri(url),
      grant_type: 'authorization_code',
    }),
  });
  const json = await res.json();
  if (!json.access_token) {
    return new Response('OAuth token exchange failed', { status: 400 });
  }
  const payload = JSON.stringify({ token: json.access_token });
  const html = '<!doctype html><html><head><script>'
    + 'window.addEventListener("message", function receiveMessage(message) {'
    + '  if (message.data === "authorizing:github") {'
    + `    window.opener.postMessage('authorization:github:success:${payload}', '*');`
    + '    window.removeEventListener("message", receiveMessage, false);'
    + '  }'
    + '}, false);'
    + 'window.opener.postMessage("authorizing:github", "*");'
    + '<\/script></head><body><p>Authorizing Decap...</p></body></html>';
  return new Response(html, { headers: { 'Content-Type': 'text/html' } });
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname === '/auth') {
      return handleAuth(url, env);
    }
    if (url.pathname === '/callback') {
      return handleCallback(url, env);
    }
    return new Response('HEXA Studio Decap OAuth proxy');
  },
};
