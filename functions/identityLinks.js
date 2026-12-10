// «حسابٌ واحد»: ربط حساب Apple أو Google بحساب تبيان القائم، والدخول به.
//
// Ported from schedule-kw (src/server/identityLinks.ts) and Mirasedu PR #400, adapted to
// Tebyan's auth model: Tebyan accounts are Firebase Auth accounts (e-mail + password made by
// the site's own sign-up, or by the admin). This module never creates an account.
//
//   Which buttons to show:      GET    /api/auth/identity/providers
//   Sign in (no session):       POST   /api/auth/identity/signin/start      {provider, native?}
//   Link (fresh password):      POST   /api/auth/identity/link/start        {provider, native?}  + Bearer ID token
//   iPhone sheet start:         GET    /api/auth/identity/app/start?challenge=…
//   Return from Apple/Google:   GET    /api/auth/identity/:provider/return   (reads "#", posts it)
//                               POST   /api/auth/identity/:provider/complete {state, id_token, bind}
//   Finish sign-in:             POST   /api/auth/identity/redeem            {ticket, verifier?} → {customToken}
//   Finish linking:             POST   /api/auth/identity/link/confirm      {ticket, verifier?} + Bearer ID token
//   My links:                   GET    /api/auth/identity/links             + Bearer ID token
//   Unlink:                     DELETE /api/auth/identity/links/:provider   + Bearer ID token
//   iPhone sheet end:           GET    /api/auth/identity/app/done          (silent page; the sheet reads the URL)
//
// Decisions (see docs/LINKED-SIGN-IN.md):
//  - OpenID Connect with no client secret: the ID token comes back in the URL fragment (Google
//    response_type=id_token; Apple "code id_token" with no scopes and response_mode=fragment; Apple's
//    code is never exchanged). No access or refresh token is requested or stored.
//  - The ID token is verified with `jose` against the provider's published keys: RS256 only, exact
//    issuer, audience = our client ID, azp, at most 15 minutes old, nonce compared in constant time.
//    Then it is dropped: no token, `sub` or e-mail is stored or logged.
//  - An identity is known only by sha256(provider|sub). It is NEVER matched by e-mail, so an Apple or
//    Google account carrying an admin's address opens nothing. Admin rights come from the Tebyan
//    account itself (owner UID or `admin` custom claim), and the custom token minted here carries no
//    claims at all.
//  - Firebase Hosting strips every cookie except `__session` before the function, so state is not
//    cookie-bound: `state` and `nonce` are random, one-time, 10 minutes, stored server-side, and bound
//    to a `bind` secret that only the starting tab keeps (sessionStorage).
//  - Completion yields a one-time, 2-minute ticket. Sign-in redeems it for a Firebase custom token;
//    linking is confirmed by the page with the SAME account's ID token. In the iPhone sheet the
//    ticket is bound to a PKCE challenge whose verifier only the page that started holds.
//  - Linking requires a password re-entry: the page re-authenticates with Firebase (password) just
//    before, and the server accepts only an ID token whose sign_in_provider is "password" and whose
//    auth_time is under LINK_FRESH_SECONDS old. Link starts are also capped per account.
//  - A link dies when the account's password changes or is reset (Firebase moves
//    tokensValidAfterTime), when the account is deleted (eraseUserData) or disabled, and on unlink.
//  - Each provider stays off until its env var is set (IDENTITY_GOOGLE_CLIENT_ID /
//    IDENTITY_APPLE_SERVICES_ID). No env var: no button and every route refuses.
//  - Transient state (flows, intents, tickets) lives in Firestore collections that the rules deny to
//    every client, so it survives instance restarts.
//
// Like accountDeletion.js this file has no require() of its own: the host injects firebase-admin
// services, `jose`, `crypto` and `express-rate-limit`, so it loads in the CommonJS function and
// bundles into the ESM server build.

const FLOW_TTL_MS = 10 * 60 * 1000;
const TICKET_TTL_MS = 2 * 60 * 1000;
const LINK_FRESH_SECONDS = 3 * 60;
const LINK_STARTS_MAX = 5;
const LINK_STARTS_WINDOW_MS = 15 * 60 * 1000;

const PROVIDERS = ["apple", "google"];
const TOKEN = /^[A-Za-z0-9_-]{43}$/;
const VERIFIER = /^[A-Za-z0-9._~-]{43,128}$/;
const ID_TOKEN = /^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/;
const SUBJECT = /^[\x21-\x7e]{1,255}$/;
const GOOGLE_CLIENT_ID = /^[0-9]{6,}-[a-z0-9]+\.apps\.googleusercontent\.com$/;
const APPLE_SERVICES_ID = /^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$/;

const OFFICIAL_ORIGINS = ["https://tebyan.dr-alfailakawi.com"];
const APP_DONE_PATH = "/api/auth/identity/app/done";
const BIND_STORAGE_KEY = "tebyan_idp_bind";
const TICKET_STORAGE_KEY = "tebyan_idp_ticket";

const COLLECTIONS = {
    links: "identityLinks",
    flows: "identityFlows",
    intents: "identityIntents",
    tickets: "identityTickets",
    guards: "identityGuards",
};

const OUTCOMES = [
    "continue", "signed-in", "linked", "unlinked", "already-linked", "not-linked", "linked-elsewhere",
    "provider-taken", "inactive", "password-required", "session-ended", "cancelled", "expired", "failed",
    "unavailable", "too-many",
];

const isProvider = (value) => value === "google" || value === "apple";

function providersFromEnv(env, warn = () => {}) {
    const set = {};
    const googleId = String((env && env.IDENTITY_GOOGLE_CLIENT_ID) || "").trim();
    if (googleId) {
        if (GOOGLE_CLIENT_ID.test(googleId)) {
            set.google = {
                id: "google",
                clientId: googleId,
                authorizeUrl: "https://accounts.google.com/o/oauth2/v2/auth",
                jwksUrl: "https://www.googleapis.com/oauth2/v3/certs",
                issuers: ["https://accounts.google.com", "accounts.google.com"],
                responseType: "id_token",
                scope: "openid email",
                extraParams: { response_mode: "fragment", prompt: "select_account" },
            };
        } else warn("IDENTITY_GOOGLE_CLIENT_ID is not a web client ID: Google sign-in stays off.");
    }
    const servicesId = String((env && env.IDENTITY_APPLE_SERVICES_ID) || "").trim();
    if (servicesId) {
        if (APPLE_SERVICES_ID.test(servicesId)) {
            set.apple = {
                id: "apple",
                clientId: servicesId,
                authorizeUrl: "https://appleid.apple.com/auth/authorize",
                jwksUrl: "https://appleid.apple.com/auth/keys",
                issuers: ["https://appleid.apple.com"],
                // With no scopes Apple allows the fragment; the code it adds is never exchanged.
                responseType: "code id_token",
                scope: "",
                extraParams: { response_mode: "fragment" },
            };
        } else warn("IDENTITY_APPLE_SERVICES_ID is not a Services ID: Apple sign-in stays off.");
    }
    return set;
}

/** The host the browser used: Firebase Hosting passes it in X-Forwarded-Host. */
function requestHost(req) {
    const forwarded = String((req.headers && req.headers["x-forwarded-host"]) || "").split(",")[0].trim();
    const host = forwarded || String((req.get && req.get("host")) || (req.headers && req.headers.host) || "");
    return host.trim().toLowerCase();
}

/** The registered origin for this request, or null. The return URL is built from it verbatim. */
function identityOriginFor(hostHeader, { production, env }) {
    const host = String(hostHeader || "").trim().toLowerCase();
    if (!/^[a-z0-9.-]+(:\d{1,5})?$/.test(host)) return null;
    const hostname = host.replace(/:\d{1,5}$/, "");
    const candidate = `https://${host}`;
    if (OFFICIAL_ORIGINS.includes(candidate)) return candidate;
    const extra = String((env && env.IDENTITY_EXTRA_ORIGINS) || "")
        .split(",")
        .map((item) => item.trim().toLowerCase().replace(/\/$/, ""))
        .filter((item) => /^https:\/\/[a-z0-9.-]+(:\d{1,5})?$/.test(item));
    if (extra.includes(candidate)) return candidate;
    // Local development only: never on a production server.
    if (!production && (hostname === "localhost" || hostname === "127.0.0.1")) return `http://${host}`;
    return null;
}

const returnUrl = (origin, provider) => `${origin}/api/auth/identity/${provider}/return`;

/** A short label the owner recognises: the Google address shortened, or «حساب Apple». */
function labelFor(provider, email) {
    if (provider === "google" && typeof email === "string") {
        const at = email.lastIndexOf("@");
        const local = email.slice(0, at);
        const domain = email.slice(at + 1);
        if (at > 0 && domain) return `${local.slice(0, 2)}•••@${domain}`.replace(/[\u0000-\u001f\u007f<>"'&]/g, "").slice(0, 80);
    }
    return provider === "apple" ? "حساب Apple" : "حساب Google";
}

const PAGE_HEAD = `<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="light dark"><meta name="referrer" content="no-referrer"><title>تبيان</title><style>body{margin:0;min-height:100vh;display:grid;place-items:center;font:16px system-ui,sans-serif;text-align:center;padding:24px}</style></head>`;
const RETURN_PAGE = `${PAGE_HEAD}<body><p>جارٍ إكمال الدخول…</p><script src="/api/auth/identity/return.js"></script></body></html>`;
const DONE_PAGE = `${PAGE_HEAD}<body><p>انتهت هذه الخطوة. ارجع إلى تطبيق تبيان.</p></body></html>`;
const PAGE_CSP = "default-src 'none'; script-src 'self'; connect-src 'self'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'";
const escapeAttr = (text) => String(text).replace(/&/g, "&amp;").replace(/"/g, "&quot;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
const startPage = (bind, url) =>
    `${PAGE_HEAD}<body><p id="idp" data-bind="${escapeAttr(bind)}" data-url="${escapeAttr(url)}">جارٍ فتح صفحة الدخول…</p><script src="/api/auth/identity/start.js"></script></body></html>`;

/** iPhone sheet start page: keeps the bind secret in this tab, then goes to the provider. */
const START_SCRIPT = `(function(){var e=document.getElementById("idp");var b=e&&e.getAttribute("data-bind")||"";var u=e&&e.getAttribute("data-url")||"";if(!/^[A-Za-z0-9_-]{43}$/.test(b)||!/^https:\\/\\/(accounts\\.google\\.com|appleid\\.apple\\.com)\\//.test(u)){location.replace("/?idp=failed");return}try{sessionStorage.setItem(${JSON.stringify(BIND_STORAGE_KEY)},b)}catch(x){}location.replace(u)})();`;

/** Return page: reads "#", wipes it from the address bar, posts the token with the bind secret, keeps the ticket in this tab only. */
const RETURN_SCRIPT = `(function(){var h=location.hash.slice(1);history.replaceState(null,"",location.pathname);var p=new URLSearchParams(h);var m=/^\\/api\\/auth\\/identity\\/(google|apple)\\/return$/.exec(location.pathname);if(!m){location.replace("/?idp=failed");return}var b="";try{b=sessionStorage.getItem(${JSON.stringify(BIND_STORAGE_KEY)})||"";sessionStorage.removeItem(${JSON.stringify(BIND_STORAGE_KEY)})}catch(x){}var body={state:p.get("state")||"",id_token:p.get("id_token")||"",error:p.get("error")||"",bind:b};fetch("/api/auth/identity/"+m[1]+"/complete",{method:"POST",credentials:"same-origin",headers:{"content-type":"application/json"},body:JSON.stringify(body)}).then(function(r){return r.json()}).then(function(j){if(j&&j.ticket){try{sessionStorage.setItem(${JSON.stringify(TICKET_STORAGE_KEY)},JSON.stringify({ticket:j.ticket,kind:j.kind,provider:m[1]}))}catch(x){}}location.replace(j&&typeof j.redirect==="string"&&j.redirect.charAt(0)==="/"&&j.redirect.charAt(1)!=="/"?j.redirect:(j&&typeof j.redirect==="string"&&j.redirect.indexOf(location.origin+"/api/auth/identity/app/done#")===0?j.redirect:"/?idp=failed&provider="+m[1]))}).catch(function(){location.replace("/?idp=failed&provider="+m[1])})})();`;

/** Exact route list (method, path). tests/identity-links.test.ts compares it with what is registered. */
const IDENTITY_ROUTES = [
    ["GET", "/api/auth/identity/providers"],
    ["POST", "/api/auth/identity/signin/start"],
    ["POST", "/api/auth/identity/link/start"],
    ["GET", "/api/auth/identity/app/start"],
    ["GET", "/api/auth/identity/app/done"],
    ["GET", "/api/auth/identity/start.js"],
    ["GET", "/api/auth/identity/return.js"],
    ["GET", "/api/auth/identity/:provider/return"],
    ["POST", "/api/auth/identity/:provider/complete"],
    ["POST", "/api/auth/identity/redeem"],
    ["POST", "/api/auth/identity/link/confirm"],
    ["GET", "/api/auth/identity/links"],
    ["DELETE", "/api/auth/identity/links/:provider"],
];

class IdentityFailure extends Error {}

/**
 * Drops every link of an account (account deletion). The revocation mark is written first and
 * checked on every use, then the link documents are deleted. Returns the number deleted.
 */
async function revokeIdentityLinks(firestore, uid, atMs = Date.now()) {
    if (!firestore || typeof uid !== "string" || !uid) return 0;
    await firestore.collection(COLLECTIONS.guards).doc(uid).set({ revokedAtMs: atMs }, { merge: true });
    const snap = await firestore.collection(COLLECTIONS.links).where("uid", "==", uid).get();
    let removed = 0;
    for (const doc of snap.docs || []) {
        await doc.ref.delete();
        removed += 1;
    }
    return removed;
}

function createIdentityLinks(deps) {
    const { getServices, jose, crypto, rateLimit } = deps;
    const env = deps.env || {};
    const production = !!deps.production;
    const now = deps.now || (() => Date.now());
    const log = deps.log || console;
    const warned = new Set();
    const warnOnce = (text) => {
        if (!warned.has(text)) {
            warned.add(text);
            log.warn(`[identity] ${text}`);
        }
    };
    const providers = deps.providers || providersFromEnv(env, warnOnce);
    const keyGenerator = deps.keyGenerator;

    const sha256hex = (text) => crypto.createHash("sha256").update(String(text)).digest("hex");
    const newToken = () => crypto.randomBytes(32).toString("base64url");
    const pkceChallenge = (verifier) => crypto.createHash("sha256").update(String(verifier)).digest("base64url");
    const sameText = (a, b) => {
        const x = Buffer.from(String(a));
        const y = Buffer.from(String(b));
        return x.length === y.length && crypto.timingSafeEqual(x, y);
    };
    const subjectHash = (provider, sub) => sha256hex(`${provider}|${sub}`);
    const linkId = (provider, subHash) => `${provider}.${subHash}`;

    const jwksCache = new Map();
    const keysFor = (provider) => {
        if (provider.keys) return provider.keys;
        let set = jwksCache.get(provider.jwksUrl);
        if (!set) {
            set = jose.createRemoteJWKSet(new URL(provider.jwksUrl), { timeoutDuration: 5000, cooldownDuration: 30000, cacheMaxAge: 600000 });
            jwksCache.set(provider.jwksUrl, set);
        }
        return set;
    };

    /** Signature (RS256 only), issuer, audience, azp, age, nonce. Returns sub and a verified e-mail (label only). */
    async function verifyIdentityToken(provider, idToken, nonce) {
        const { payload } = await jose.jwtVerify(idToken, keysFor(provider), {
            issuer: provider.issuers,
            audience: provider.clientId,
            algorithms: ["RS256"],
            clockTolerance: 60,
            maxTokenAge: "15m",
            requiredClaims: ["sub", "iat", "exp", "nonce"],
            currentDate: new Date(now()),
        });
        if (typeof payload.nonce !== "string" || !sameText(payload.nonce, nonce)) throw new IdentityFailure("nonce");
        if (Array.isArray(payload.aud) && payload.aud.length > 1 && payload.azp !== provider.clientId) throw new IdentityFailure("azp");
        if (payload.azp !== undefined && payload.azp !== provider.clientId) throw new IdentityFailure("azp");
        if (typeof payload.sub !== "string" || !SUBJECT.test(payload.sub)) throw new IdentityFailure("sub");
        const verified = payload.email_verified === true || payload.email_verified === "true";
        return { sub: payload.sub, email: typeof payload.email === "string" && verified ? payload.email : undefined };
    }

    const noStore = (res) => {
        res.setHeader("Cache-Control", "no-store");
        res.setHeader("Referrer-Policy", "no-referrer");
    };
    const refuse = (res, status, code) => res.status(status).json({ error: code, code });
    const originOf = (req) => identityOriginFor(requestHost(req), { production, env });
    const enabled = (req) => {
        const on = Boolean(originOf(req));
        return { apple: on && Boolean(providers.apple), google: on && Boolean(providers.google) };
    };

    /* ── Firestore-backed one-time state ── */
    /** Every transient document also carries `expiresAt` (a Date, stored as a Timestamp) for an optional TTL policy. */
    async function put(firestore, collection, id, value) {
        const expiresAt = value.expiresAtMs ? { expiresAt: new Date(value.expiresAtMs) } : {};
        await firestore.collection(collection).doc(id).set({ ...value, ...expiresAt });
    }
    /** Takes a document and deletes it in the same transaction: one use, within its lifetime. */
    async function take(firestore, collection, id) {
        const ref = firestore.collection(collection).doc(id);
        return firestore.runTransaction(async (tx) => {
            const snap = await tx.get(ref);
            if (!snap.exists) return null;
            tx.delete(ref);
            const value = snap.data() || {};
            return Number(value.expiresAtMs || 0) > now() ? value : null;
        });
    }

    async function guardOf(firestore, uid) {
        const snap = await firestore.collection(COLLECTIONS.guards).doc(uid).get();
        return snap.exists ? snap.data() || {} : {};
    }

    /** The Firebase account behind a uid: exists, enabled, and when its credentials last changed. */
    async function accountOf(auth, uid) {
        try {
            const user = await auth.getUser(uid);
            const changed = Date.parse(String(user.tokensValidAfterTime || "")) || 0;
            return { uid: user.uid, disabled: !!user.disabled, credentialsChangedAtMs: changed };
        } catch (_) {
            return null;
        }
    }

    /** A live link: the account exists, and the link is newer than its revocation mark and its last password change. */
    async function liveAccount(services, link) {
        if (!link || typeof link.uid !== "string") return null;
        const account = await accountOf(services.auth, link.uid);
        if (!account) return null;
        const linkedAt = Number(link.linkedAtMs || 0);
        const guard = await guardOf(services.firestore, link.uid);
        if (linkedAt <= Number(guard.revokedAtMs || 0)) return null;
        if (linkedAt <= account.credentialsChangedAtMs) return null;
        return account;
    }

    /** The signed-in Tebyan account from a Bearer Firebase ID token (revocation checked), or null. */
    async function sessionOf(req, services) {
        const authz = String((req.header && req.header("Authorization")) || "");
        const idToken = authz.startsWith("Bearer ") ? authz.slice(7).trim() : "";
        if (!idToken || idToken.length > 8192) return null;
        try {
            return await services.auth.verifyIdToken(idToken, true);
        } catch (_) {
            return null;
        }
    }

    /** Caps link starts per account (checked and reserved in one transaction, before anything else). */
    async function reserveLinkStart(firestore, uid) {
        const ref = firestore.collection(COLLECTIONS.guards).doc(uid);
        return firestore.runTransaction(async (tx) => {
            const snap = await tx.get(ref);
            const data = snap.exists ? snap.data() || {} : {};
            const at = now();
            const recent = (Array.isArray(data.linkStarts) ? data.linkStarts : []).filter((t) => at - Number(t) < LINK_STARTS_WINDOW_MS);
            if (recent.length >= LINK_STARTS_MAX) return false;
            recent.push(at);
            tx.set(ref, { linkStarts: recent }, { merge: true });
            return true;
        });
    }

    async function startFlow(firestore, provider, origin, fields) {
        const state = newToken();
        const nonce = newToken();
        const bind = newToken();
        const startedAtMs = now();
        await put(firestore, COLLECTIONS.flows, sha256hex(state), {
            kind: fields.kind,
            uid: fields.uid || null,
            challenge: fields.challenge || null,
            provider: provider.id,
            nonce,
            bindHash: sha256hex(bind),
            origin,
            startedAtMs,
            expiresAtMs: startedAtMs + FLOW_TTL_MS,
        });
        const url = new URL(provider.authorizeUrl);
        const params = {
            client_id: provider.clientId,
            redirect_uri: returnUrl(origin, provider.id),
            response_type: provider.responseType,
            state,
            nonce,
            ...(provider.scope ? { scope: provider.scope } : {}),
            ...provider.extraParams,
        };
        for (const [name, value] of Object.entries(params)) url.searchParams.set(name, value);
        return { url: url.toString(), bind };
    }

    const webTarget = (outcome, provider, kind) =>
        `/?${new URLSearchParams({ idp: outcome, ...(isProvider(provider) ? { provider } : {}), ...(kind === "link" ? { kind } : {}) }).toString()}`;
    // The result rides in the fragment, never the query: the one-time code reaches no server log.
    const appTarget = (origin, result) => `${origin}${APP_DONE_PATH}#${result}`;

    async function complete(req, services) {
        const providerId = String(req.params.provider || "");
        const provider = isProvider(providerId) ? providers[providerId] : undefined;
        const body = req.body && typeof req.body === "object" ? req.body : {};
        const state = String(body.state || "");
        const bind = String(body.bind || "");
        if (!provider || !TOKEN.test(state)) return { redirect: webTarget("expired", providerId) };
        const flow = await take(services.firestore, COLLECTIONS.flows, sha256hex(state));
        if (!flow || flow.provider !== provider.id) return { redirect: webTarget("expired", providerId) };
        const finish = (outcome) =>
            flow.challenge ? { redirect: appTarget(flow.origin, `error=${outcome}`) } : { redirect: webTarget(outcome, provider.id, flow.kind) };
        // Only the tab that started may finish: a planted or stolen return link completes nothing.
        if (!TOKEN.test(bind) || !sameText(sha256hex(bind), flow.bindHash)) {
            log.warn("[identity] return without the browser binding of its flow; refused.");
            return finish("expired");
        }
        if (body.error) return finish("cancelled");
        const idToken = String(body.id_token || "");
        if (idToken.length > 8192 || !ID_TOKEN.test(idToken)) return finish("failed");
        let sub;
        let email;
        try {
            ({ sub, email } = await verifyIdentityToken(provider, idToken, flow.nonce));
        } catch (error) {
            const reason = error instanceof IdentityFailure ? error.message : String((error && error.code) || "verification failed");
            log.warn(`[identity] ${provider.id} token refused: ${reason}`);
            return finish("failed");
        }
        const subHash = subjectHash(provider.id, sub);
        const label = labelFor(provider.id, email);
        const ticketCode = newToken();
        const base = {
            provider: provider.id,
            subHash,
            label,
            challenge: flow.challenge || null,
            flowStartedAtMs: flow.startedAtMs,
            expiresAtMs: now() + TICKET_TTL_MS,
        };

        if (flow.kind === "signin") {
            const id = linkId(provider.id, subHash);
            const snap = await services.firestore.collection(COLLECTIONS.links).doc(id).get();
            const link = snap.exists ? snap.data() : null;
            const account = await liveAccount(services, link);
            if (!link || !account) {
                log.info(`[identity] ${provider.id} sign-in refused: not linked`);
                return finish("not-linked");
            }
            if (account.disabled) return finish("inactive");
            await put(services.firestore, COLLECTIONS.tickets, sha256hex(ticketCode), { ...base, kind: "signin", uid: link.uid, linkId: id });
            return flow.challenge
                ? { redirect: appTarget(flow.origin, `code=${ticketCode}`) }
                : { redirect: webTarget("continue", provider.id), ticket: ticketCode, kind: "signin" };
        }

        // Linking is not written here: the page confirms it with the same account's ID token.
        if (!flow.uid) return finish("session-ended");
        await put(services.firestore, COLLECTIONS.tickets, sha256hex(ticketCode), { ...base, kind: "link", uid: flow.uid });
        return flow.challenge
            ? { redirect: appTarget(flow.origin, `code=${ticketCode}`) }
            : { redirect: webTarget("continue", provider.id, "link"), ticket: ticketCode, kind: "link" };
    }

    /** One-time ticket of the wanted kind, with the PKCE verifier when it was issued to the iPhone sheet. */
    async function takeTicket(services, body, kind) {
        const code = String((body && body.ticket) || "");
        const verifier = body && body.verifier !== undefined ? String(body.verifier) : "";
        if (!TOKEN.test(code) || (verifier && !VERIFIER.test(verifier))) return null;
        const ticket = await take(services.firestore, COLLECTIONS.tickets, sha256hex(code));
        if (!ticket || ticket.kind !== kind) return null;
        if (ticket.challenge) {
            if (!verifier || !sameText(ticket.challenge, pkceChallenge(verifier))) return null;
        } else if (verifier) return null;
        return ticket;
    }

    /**
     * Links the identity to the account in one transaction: an identity live on another account is
     * refused, and an account has at most one identity per provider.
     */
    async function commitLink(services, ticket) {
        const { firestore } = services;
        const uid = ticket.uid;
        const account = await accountOf(services.auth, uid);
        if (!account || account.disabled) return "session-ended";
        const guardBefore = await guardOf(firestore, uid);
        // A link started before a revocation or a password change that happened meanwhile is not revived.
        if (ticket.flowStartedAtMs <= Number(guardBefore.revokedAtMs || 0)) return "session-ended";
        if (ticket.flowStartedAtMs <= account.credentialsChangedAtMs) return "session-ended";

        const id = linkId(ticket.provider, ticket.subHash);
        const mineSnap = await firestore.collection(COLLECTIONS.links).where("uid", "==", uid).get();
        const mine = (mineSnap.docs || []).map((d) => ({ id: d.id, ref: d.ref, data: d.data() || {} }));
        const linkedAtMs = Math.max(now(), Number(guardBefore.revokedAtMs || 0) + 1, account.credentialsChangedAtMs + 1);
        const isLiveMine = (row) =>
            Number(row.data.linkedAtMs || 0) > Number(guardBefore.revokedAtMs || 0) && Number(row.data.linkedAtMs || 0) > account.credentialsChangedAtMs;

        return firestore.runTransaction(async (tx) => {
            const linkRef = firestore.collection(COLLECTIONS.links).doc(id);
            const guardRef = firestore.collection(COLLECTIONS.guards).doc(uid);
            const current = await tx.get(linkRef);
            const guard = await tx.get(guardRef);
            const revokedAt = Number(((guard.exists && guard.data()) || {}).revokedAtMs || 0);
            if (ticket.flowStartedAtMs <= revokedAt) return "session-ended";
            if (current.exists) {
                const row = current.data() || {};
                const linkedAt = Number(row.linkedAtMs || 0);
                if (row.uid === uid && linkedAt > revokedAt && linkedAt > account.credentialsChangedAtMs) return "already-linked";
                // One identity, one account: a link still live on another account blocks this one.
                if (row.uid !== uid && (await liveAccount(services, row))) return "linked-elsewhere";
            }
            if (mine.some((row) => row.data.provider === ticket.provider && row.id !== id && isLiveMine(row))) return "provider-taken";
            // Stale records of this provider on this account are cleaned up.
            for (const row of mine) if (row.data.provider === ticket.provider && row.id !== id) tx.delete(row.ref);
            tx.set(linkRef, {
                provider: ticket.provider,
                subHash: ticket.subHash,
                uid,
                label: ticket.label,
                linkedAtMs,
                linkedAt: new Date(linkedAtMs).toISOString(),
            });
            return "linked";
        });
    }

    const servicesOr503 = async (res) => {
        const services = await getServices();
        if (!services) {
            refuse(res, 503, "unavailable");
            return null;
        }
        return services;
    };

    /** The provider asked for and the origin, or a refusal. */
    const context = (req, res) => {
        const requested = req.body && req.body.provider;
        const provider = isProvider(requested) ? providers[requested] : undefined;
        const origin = originOf(req);
        if (!provider || !origin) {
            refuse(res, 400, "unavailable");
            return null;
        }
        return { origin, provider };
    };
    /** The official app's challenge, "" for a browser, or null for a malformed one. */
    const nativeChallenge = (body) => {
        if (!body || body.native === undefined) return "";
        const challenge = String((body.native && body.native.challenge) || "");
        return TOKEN.test(challenge) ? challenge : null;
    };

    const asyncRoute = (fn) => (req, res, next) => {
        Promise.resolve(fn(req, res)).catch((error) => {
            log.error("[identity] route failed:", error && error.code ? error.code : "error");
            if (!res.headersSent) refuse(res, 500, "failed");
            else if (typeof next === "function") next();
        });
    };

    function register(app) {
        const limiter = (limit) =>
            rateLimit({
                windowMs: 60000,
                limit,
                standardHeaders: true,
                legacyHeaders: false,
                ...(keyGenerator ? { keyGenerator, validate: false } : {}),
                message: { error: "too-many", code: "too-many" },
            });
        const lim = deps.limits || {};
        const startLimit = limiter(lim.start || 20);
        const callbackLimit = limiter(lim.callback || 30);
        const confirmLimit = limiter(lim.confirm || 10);
        const readLimit = limiter(lim.read || 60);

        app.get("/api/auth/identity/providers", readLimit, (req, res) => {
            noStore(res);
            res.json(enabled(req));
        });

        app.post("/api/auth/identity/signin/start", startLimit, asyncRoute(async (req, res) => {
            noStore(res);
            const ctx = context(req, res);
            if (!ctx) return;
            const challenge = nativeChallenge(req.body);
            if (challenge === null) return refuse(res, 400, "expired");
            const services = await servicesOr503(res);
            if (!services) return;
            if (challenge) {
                await put(services.firestore, COLLECTIONS.intents, challenge, { kind: "signin", provider: ctx.provider.id, uid: null, expiresAtMs: now() + TICKET_TTL_MS });
                return res.json({ native: true });
            }
            res.json(await startFlow(services.firestore, ctx.provider, ctx.origin, { kind: "signin" }));
        }));

        app.post("/api/auth/identity/link/start", startLimit, asyncRoute(async (req, res) => {
            noStore(res);
            const ctx = context(req, res);
            if (!ctx) return;
            const services = await servicesOr503(res);
            if (!services) return;
            const session = await sessionOf(req, services);
            if (!session) return refuse(res, 401, "session-ended");
            // Rate limit first, per account, reserved before any other check.
            if (!(await reserveLinkStart(services.firestore, session.uid))) return refuse(res, 429, "too-many");
            // Password re-entry: the page re-authenticated with the password a moment ago.
            const provider = session.firebase && session.firebase.sign_in_provider;
            const authTime = Number(session.auth_time || 0);
            if (provider !== "password" || !authTime || now() - authTime * 1000 > LINK_FRESH_SECONDS * 1000) {
                return refuse(res, 403, "password-required");
            }
            const account = await accountOf(services.auth, session.uid);
            if (!account) return refuse(res, 401, "session-ended");
            if (account.disabled) return refuse(res, 403, "inactive");
            const challenge = nativeChallenge(req.body);
            if (challenge === null) return refuse(res, 400, "expired");
            if (challenge) {
                await put(services.firestore, COLLECTIONS.intents, challenge, { kind: "link", provider: ctx.provider.id, uid: session.uid, expiresAtMs: now() + TICKET_TTL_MS });
                return res.json({ native: true });
            }
            res.json(await startFlow(services.firestore, ctx.provider, ctx.origin, { kind: "link", uid: session.uid }));
        }));

        // iPhone sheet: starts the provider flow for an intent the page registered for this challenge.
        app.get("/api/auth/identity/app/start", startLimit, asyncRoute(async (req, res) => {
            noStore(res);
            const origin = originOf(req);
            const challenge = String((req.query && req.query.challenge) || "");
            const bounce = (outcome) => res.redirect(302, appTarget(origin || OFFICIAL_ORIGINS[0], `error=${outcome}`));
            if (!origin) return bounce("unavailable");
            if (!TOKEN.test(challenge)) return bounce("expired");
            const services = await getServices();
            if (!services) return bounce("unavailable");
            const intent = await take(services.firestore, COLLECTIONS.intents, challenge);
            if (!intent) return bounce("expired");
            const provider = providers[intent.provider];
            if (!provider) return bounce("unavailable");
            const started = await startFlow(services.firestore, provider, origin, { kind: intent.kind, uid: intent.uid, challenge });
            res.setHeader("Content-Security-Policy", PAGE_CSP);
            res.type("html").send(startPage(started.bind, started.url));
        }));

        // End of the iPhone sheet: the sheet catches the URL before it loads. Opened in a plain browser,
        // it is a silent page that shows no code and loads nothing.
        app.get(APP_DONE_PATH, readLimit, (_req, res) => {
            noStore(res);
            res.setHeader("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'");
            res.type("html").send(DONE_PAGE);
        });

        app.get("/api/auth/identity/start.js", readLimit, (_req, res) => {
            res.setHeader("Cache-Control", "no-cache");
            res.type("application/javascript").send(START_SCRIPT);
        });
        app.get("/api/auth/identity/return.js", readLimit, (_req, res) => {
            res.setHeader("Cache-Control", "no-cache");
            res.type("application/javascript").send(RETURN_SCRIPT);
        });

        app.get("/api/auth/identity/:provider/return", callbackLimit, (req, res) => {
            noStore(res);
            if (!isProvider(String(req.params.provider || ""))) return res.status(404).end();
            res.setHeader("Content-Security-Policy", PAGE_CSP);
            res.type("html").send(RETURN_PAGE);
        });

        app.post("/api/auth/identity/:provider/complete", callbackLimit, asyncRoute(async (req, res) => {
            noStore(res);
            if (!isProvider(String(req.params.provider || ""))) return res.status(404).end();
            const services = await getServices();
            if (!services) return res.json({ redirect: webTarget("unavailable", req.params.provider) });
            res.json(await complete(req, services));
        }));

        app.post("/api/auth/identity/redeem", confirmLimit, asyncRoute(async (req, res) => {
            noStore(res);
            const services = await servicesOr503(res);
            if (!services) return;
            const ticket = await takeTicket(services, req.body, "signin");
            if (!ticket || !ticket.linkId) return refuse(res, 400, "expired");
            // The link is still live and still points at the same account as when the ticket was issued.
            const snap = await services.firestore.collection(COLLECTIONS.links).doc(ticket.linkId).get();
            const link = snap.exists ? snap.data() : null;
            const account = await liveAccount(services, link);
            if (!link || !account || link.uid !== ticket.uid) return refuse(res, 401, "not-linked");
            if (account.disabled) return refuse(res, 403, "inactive");
            // No developer claims: the token carries the uid only, so it can never grant admin by itself.
            const customToken = await services.auth.createCustomToken(link.uid);
            await snap.ref.set({ lastUsedAt: new Date(now()).toISOString() }, { merge: true });
            log.info(`[identity] ${ticket.provider} sign-in`);
            res.json({ outcome: "signed-in", provider: ticket.provider, customToken });
        }));

        app.post("/api/auth/identity/link/confirm", confirmLimit, asyncRoute(async (req, res) => {
            noStore(res);
            const services = await servicesOr503(res);
            if (!services) return;
            const ticket = await takeTicket(services, req.body, "link");
            if (!ticket) return refuse(res, 400, "expired");
            const session = await sessionOf(req, services);
            // Only the account that started may confirm: nobody links someone else's identity to their account.
            if (!session || session.uid !== ticket.uid) return refuse(res, 401, "session-ended");
            const outcome = await commitLink(services, ticket);
            log.info(`[identity] ${ticket.provider} link: ${outcome}`);
            const ok = outcome === "linked" || outcome === "already-linked";
            res.status(ok ? 200 : outcome === "session-ended" ? 401 : 409).json({ outcome, code: outcome, provider: ticket.provider });
        }));

        app.get("/api/auth/identity/links", readLimit, asyncRoute(async (req, res) => {
            noStore(res);
            const services = await servicesOr503(res);
            if (!services) return;
            const session = await sessionOf(req, services);
            if (!session) return refuse(res, 401, "session-ended");
            const snap = await services.firestore.collection(COLLECTIONS.links).where("uid", "==", session.uid).get();
            const links = [];
            for (const doc of snap.docs || []) {
                const row = doc.data() || {};
                if (!(await liveAccount(services, row))) continue;
                links.push({ provider: row.provider, label: row.label, linkedAt: row.linkedAt, lastUsedAt: row.lastUsedAt || null });
            }
            links.sort((a, b) => PROVIDERS.indexOf(a.provider) - PROVIDERS.indexOf(b.provider));
            const password = session.firebase && session.firebase.sign_in_provider;
            res.json({ available: Boolean(originOf(req)), providers: enabled(req), links, viaPassword: password === "password" });
        }));

        app.delete("/api/auth/identity/links/:provider", confirmLimit, asyncRoute(async (req, res) => {
            noStore(res);
            const provider = String(req.params.provider || "");
            if (!isProvider(provider)) return res.status(404).json({ error: "unknown", code: "failed" });
            const services = await servicesOr503(res);
            if (!services) return;
            const session = await sessionOf(req, services);
            if (!session) return refuse(res, 401, "session-ended");
            const snap = await services.firestore.collection(COLLECTIONS.links).where("uid", "==", session.uid).get();
            const rows = (snap.docs || []).filter((d) => (d.data() || {}).provider === provider);
            for (const d of rows) await d.ref.delete();
            if (!rows.length) return refuse(res, 404, "not-linked");
            log.info(`[identity] ${provider} unlinked`);
            res.json({ outcome: "unlinked", provider });
        }));
    }

    return { register, providers, verifyIdentityToken, subjectHash, linkId };
}

module.exports = {
    createIdentityLinks,
    revokeIdentityLinks,
    providersFromEnv,
    identityOriginFor,
    requestHost,
    labelFor,
    IDENTITY_ROUTES,
    COLLECTIONS,
    OUTCOMES,
    OFFICIAL_ORIGINS,
    APP_DONE_PATH,
    BIND_STORAGE_KEY,
    TICKET_STORAGE_KEY,
    FLOW_TTL_MS,
    TICKET_TTL_MS,
    LINK_FRESH_SECONDS,
    LINK_STARTS_MAX,
};
