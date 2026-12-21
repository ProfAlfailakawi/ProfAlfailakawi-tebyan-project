"use strict";
// Who is calling the AI endpoints, for the rate limit and the daily quota. Pure helpers: tests run them
// (tests/ai-guard.test.ts), and both backends use them (functions/index.js, server.ts).

const toPositiveInt = (value, fallback) => {
    const parsed = Number.parseInt(String(value ?? ""), 10);
    return Number.isFinite(parsed) && parsed > 0 ? parsed : fallback;
};

/**
 * The client address as the trusted proxies saw it. Each proxy *appends* the address it received the request
 * from, so only the right end of X-Forwarded-For is trustworthy; the left end is whatever the client wrote.
 * `hops` = how many proxies in front of us append an entry (1: Google's front end, the default; Express's
 * `trust proxy` = 1 gives the same value as `req.ip`). Never the first, client-controlled value.
 */
function clientIp(req, hops = 1) {
    const raw = String((req && req.headers && req.headers["x-forwarded-for"]) || "");
    const chain = raw.split(",").map((s) => s.trim()).filter(Boolean);
    const n = Math.max(1, toPositiveInt(hops, 1));
    if (chain.length >= n) return chain[chain.length - n];
    return String((req && (req.ip || (req.socket && req.socket.remoteAddress))) || "unknown");
}

/**
 * The key for a guest (no verified ID token) until the hop count is measured with GET /api/_xff: the trusted entry
 * (`clientIp`) paired with the first entry. If the trusted entry turns out to be a shared Google/Hosting egress
 * address, the first entry still separates real people, so the whole site never shares one bucket. A client that
 * rotates its first entry only escapes its own per-address guest limit, as before this change.
 */
function guestKey(req, hops = 1) {
    // Measured behind Firebase Hosting: the right-counted entry is the real client, and a client-written first value is replaced by Hosting.
    return clientIp(req, hops);
}

/** The signed-in caller's uid from `Authorization: Bearer <Firebase ID token>`, or null (absent or invalid). */
async function bearerUid(req, verifyIdToken) {
    const authz = String((req && typeof req.header === "function" ? req.header("Authorization") : req && req.headers && req.headers.authorization) || "");
    if (!authz.startsWith("Bearer ")) return null;
    const token = authz.slice(7).trim();
    if (!token || typeof verifyIdToken !== "function") return null;
    try {
        const decoded = await verifyIdToken(token);
        return decoded && typeof decoded.uid === "string" && decoded.uid ? decoded.uid : null;
    } catch (err) {
        // The code only: the token itself is never logged.
        console.warn("ID token rejected:", err && err.code ? err.code : "invalid");
        return null;
    }
}

/** Fixed-window limiter, per key (the uid when signed in, else the client address). */
function createRateLimiter({ windowMs, max, now = Date.now }) {
    const buckets = new Map();
    return function limited(key) {
        const t = now();
        const bucket = buckets.get(key);
        if (!bucket || t - bucket.start >= windowMs) {
            buckets.set(key, { start: t, count: 1 });
            if (buckets.size > 5000) {
                for (const [k, v] of buckets) if (t - v.start >= windowMs) buckets.delete(k);
            }
            return false;
        }
        bucket.count += 1;
        return bucket.count > max;
    };
}

/**
 * A modest per-user daily allowance (UTC day) for callers with a verified ID token. In memory: the function runs
 * with maxInstances 1, so this is one count per user until the instance is recycled (a cold start resets it).
 */
function createDailyQuota({ max, now = Date.now }) {
    const counts = new Map();
    let day = "";
    return function overQuota(uid) {
        const today = new Date(now()).toISOString().slice(0, 10);
        if (today !== day) { counts.clear(); day = today; }
        const next = (counts.get(uid) || 0) + 1;
        counts.set(uid, next);
        return next > max;
    };
}

/** Guests only: the caller's own limits first, then the totals for all guests (a caller already over its own limit does not use up the totals). */
function createGuestGate({ keyOf, perCaller, total }) {
    return (req, uid) => !uid && (perCaller.some((over) => over(keyOf(req))) || total.some((over) => over("all")));
}

/** How many X-Forwarded-For entries arrived: a number only, never an address (for GET /api/_xff). */
function xffCount(req) {
    const raw = String((req && req.headers && req.headers["x-forwarded-for"]) || "");
    return raw.split(",").map((s) => s.trim()).filter(Boolean).length;
}

module.exports = { xffCount, guestKey, clientIp, bearerUid, createRateLimiter, createDailyQuota, createGuestGate, toPositiveInt };
