// Cloudflare Worker behind the private install link.
//
// GitHub Actions uploads the signed app to /upload and proves who it is with GitHub's own
// short-lived token, so there is no upload password to keep. The install page is at
// /<LINK_KEY>/. Everything else is "not found".
//
// Bindings: APPS (KV namespace), LINK_KEY (secret), REPOSITORY_ID (text).

const ISSUER = "https://token.actions.githubusercontent.com";
const WORKFLOW = "/.github/workflows/install-link.yml@refs/heads/main";
const BUNDLE_ID = "com.starchip942.RadarBrowser";
const MAX_SIZE = 24 * 1024 * 1024;

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname === "/upload") return upload(request, env, url.origin);
    if (request.method !== "GET" && request.method !== "HEAD") return notFound();

    const [, key, file, ...rest] = url.pathname.split("/");
    if (!env.LINK_KEY || key !== env.LINK_KEY || rest.length) return notFound();
    const { value, metadata } = await env.APPS.getWithMetadata("app", "arrayBuffer");
    const base = `${url.origin}/${env.LINK_KEY}`;

    if (file === "" || file === undefined) return reply(page(base, value && metadata), "text/html; charset=utf-8");
    if (!value) return notFound();
    if (file === "manifest.plist") return reply(manifest(base, metadata), "text/xml; charset=utf-8");
    if (file === "app.ipa") return reply(value, "application/octet-stream");
    return notFound();
  },
};

async function upload(request, env, origin) {
  if (request.method !== "PUT") return notFound();
  const token = (request.headers.get("Authorization") || "").replace(/^Bearer /, "");
  if (!(await isOurWorkflow(token, env, origin))) return new Response("Not allowed\n", { status: 403 });
  const version = request.headers.get("X-App-Version") || "";
  if (!/^\d+(\.\d+)*$/.test(version)) return new Response("Bad version\n", { status: 400 });
  const app = await request.arrayBuffer();
  if (app.byteLength === 0 || app.byteLength > MAX_SIZE) return new Response("Bad size\n", { status: 400 });
  await env.APPS.put("app", app, { metadata: { version, uploaded: new Date().toISOString() } });
  return new Response("Saved\n");
}

async function isOurWorkflow(token, env, origin) {
  try {
    const [head, body, signature] = token.split(".");
    const { kid, alg } = JSON.parse(text(head));
    if (alg !== "RS256") return false;
    const { keys } = await (await fetch(`${ISSUER}/.well-known/jwks`)).json();
    const jwk = keys.find((k) => k.kid === kid);
    if (!jwk) return false;
    const algorithm = { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" };
    const key = await crypto.subtle.importKey(
      "jwk", { kty: jwk.kty, n: jwk.n, e: jwk.e }, algorithm, false, ["verify"]);
    const signed = new TextEncoder().encode(`${head}.${body}`);
    if (!(await crypto.subtle.verify(algorithm, key, bytes(signature), signed))) return false;
    const claims = JSON.parse(text(body));
    const now = Date.now() / 1000;
    return claims.iss === ISSUER
      && claims.aud === origin
      && claims.exp > now
      && claims.nbf <= now + 60
      && Boolean(env.REPOSITORY_ID)
      && claims.repository_id === env.REPOSITORY_ID
      && claims.event_name === "workflow_dispatch"
      && claims.workflow_ref.endsWith(WORKFLOW);
  } catch {
    return false;
  }
}

function bytes(base64url) {
  const binary = atob(base64url.replace(/-/g, "+").replace(/_/g, "/"));
  return Uint8Array.from(binary, (c) => c.charCodeAt(0));
}

const text = (base64url) => new TextDecoder().decode(bytes(base64url));

const notFound = () => new Response("Not found\n", { status: 404 });

const reply = (body, type) => new Response(body, {
  headers: {
    "Content-Type": type,
    "Cache-Control": "no-store",
    "Referrer-Policy": "no-referrer",
    "X-Robots-Tag": "noindex, nofollow",
  },
});

const manifest = (base, { version }) => `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>items</key><array><dict>
<key>assets</key><array><dict>
<key>kind</key><string>software-package</string>
<key>url</key><string>${base}/app.ipa</string>
</dict></array>
<key>metadata</key><dict>
<key>bundle-identifier</key><string>${BUNDLE_ID}</string>
<key>bundle-version</key><string>${version}</string>
<key>kind</key><string>software</string>
<key>title</key><string>RadarBrowser</string>
</dict>
</dict></array></dict></plist>
`;

const page = (base, app) => `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>RadarBrowser</title>
<style>
  :root { color-scheme: light dark; }
  body { font: 17px/1.5 -apple-system, sans-serif; max-width: 26em; margin: 15vh auto; padding: 0 1.5em; }
  a.install { display: block; padding: .8em; border-radius: .8em; background: #0a66d8; color: #fff;
    text-align: center; text-decoration: none; font-weight: 600; }
</style></head><body>
<h1>RadarBrowser</h1>
${app ? `<p>Private build ${app.version}. It installs only on the owner's registered devices.</p>
<p><a class="install" href="itms-services://?action=download-manifest&amp;url=${encodeURIComponent(`${base}/manifest.plist`)}">Install</a></p>
<p>Open this page in Safari. After you tap Install, look for the app on your Home Screen.</p>`
  : "<p>No build has been uploaded yet.</p>"}
</body></html>
`;
