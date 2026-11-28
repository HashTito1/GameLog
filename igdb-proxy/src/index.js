/**
 * IGDB proxy for GameLog, on Cloudflare Workers (free plan).
 *
 * The app sends its IGDB query (Apicalypse text) to
 *   POST https://<worker-url>/<endpoint>        e.g. /games
 * with the signed-in user's Firebase ID token as `Authorization: Bearer ...`.
 * The Worker checks that token, gets a Twitch app token with the client
 * secret (a Worker secret, never in the app), renews it before it expires,
 * and forwards the query to IGDB.
 *
 * It also uploads profile pictures and banners to ImgBB at POST /upload-image,
 * so the ImgBB key stays here instead of in the app.
 *
 * Steam linking and library import live in steam.js, under /steam/*.
 *
 * Secrets:  npx wrangler secret put IGDB_CLIENT_ID
 *           npx wrangler secret put IGDB_CLIENT_SECRET
 *           npx wrangler secret put IMGBB_API_KEY
 *           npx wrangler secret put STEAM_API_KEY
 *           npx wrangler secret put STEAM_LINK_SECRET   (any random 32+ characters)
 * Variable: FIREBASE_PROJECT_ID (in wrangler.toml)
 */

import * as steam from "./steam.js";

const IGDB_BASE = "https://api.igdb.com/v4";
// Only the endpoints the app uses. Add to this list when the app needs more.
const ALLOWED_ENDPOINTS = new Set(["games", "genres", "platforms"]);
const MAX_QUERY_LENGTH = 4000;
// ImgBB accepts up to 32 MB; profile pictures and banners are far smaller.
const MAX_IMAGE_BASE64_LENGTH = 12 * 1024 * 1024;
const FIREBASE_JWKS_URL =
  "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com";
// Cache key for the Twitch token in the Workers cache (not a real request).
const TOKEN_CACHE_KEY = "https://igdb-proxy.internal/twitch-app-token";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers": "Authorization, Content-Type, Accept",
  "Access-Control-Max-Age": "86400",
};

function json(status, body) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", ...CORS_HEADERS },
  });
}

// ---------------------------------------------------------------------------
// Firebase ID token verification (RS256 JWT signed by Google).
// ---------------------------------------------------------------------------

let jwksCache = { keys: null, expiresAt: 0 };

async function fetchFirebaseKeys() {
  const now = Date.now();
  if (jwksCache.keys && now < jwksCache.expiresAt) return jwksCache.keys;
  const res = await fetch(FIREBASE_JWKS_URL);
  if (!res.ok) throw new Error(`Couldn't load Firebase signing keys (HTTP ${res.status})`);
  const { keys } = await res.json();
  const maxAge = Number((res.headers.get("Cache-Control") || "").match(/max-age=(\d+)/)?.[1] || 3600);
  jwksCache = { keys, expiresAt: now + maxAge * 1000 };
  return keys;
}

function base64UrlToBytes(s) {
  const b64 = s.replace(/-/g, "+").replace(/_/g, "/") + "===".slice((s.length + 3) % 4);
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

function decodeJsonPart(part) {
  return JSON.parse(new TextDecoder().decode(base64UrlToBytes(part)));
}

/**
 * Returns the token's claims if it is a valid, unexpired Firebase ID token
 * for `projectId`; throws otherwise. `getKeys` returns a JWK list.
 */
export async function verifyFirebaseIdToken(token, projectId, getKeys = fetchFirebaseKeys, nowMs = Date.now()) {
  const parts = token.split(".");
  if (parts.length !== 3) throw new Error("malformed token");
  const [h, p, s] = parts;
  const header = decodeJsonPart(h);
  const claims = decodeJsonPart(p);
  if (header.alg !== "RS256" || !header.kid) throw new Error("unexpected token header");

  const jwk = (await getKeys()).find((k) => k.kid === header.kid);
  if (!jwk) throw new Error("unknown signing key");
  const key = await crypto.subtle.importKey(
    "jwk",
    { kty: jwk.kty, n: jwk.n, e: jwk.e, alg: "RS256", ext: true },
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["verify"],
  );
  const ok = await crypto.subtle.verify(
    "RSASSA-PKCS1-v1_5",
    key,
    base64UrlToBytes(s),
    new TextEncoder().encode(`${h}.${p}`),
  );
  if (!ok) throw new Error("bad signature");

  const now = Math.floor(nowMs / 1000);
  const skew = 300; // allow 5 minutes of clock difference
  if (claims.aud !== projectId) throw new Error("wrong audience");
  if (claims.iss !== `https://securetoken.google.com/${projectId}`) throw new Error("wrong issuer");
  if (typeof claims.sub !== "string" || !claims.sub) throw new Error("no user");
  if (typeof claims.exp !== "number" || claims.exp + skew < now) throw new Error("expired");
  if (typeof claims.iat !== "number" || claims.iat - skew > now) throw new Error("issued in the future");
  return claims;
}

// ---------------------------------------------------------------------------
// Twitch app token, cached across requests and renewed before it expires.
// ---------------------------------------------------------------------------

let memoryToken = { value: null, expiresAt: 0 };

async function getAppToken(env, { forceRefresh = false } = {}) {
  const now = Date.now();
  const earlyMs = 10 * 60 * 1000; // renew 10 minutes early
  if (!forceRefresh && memoryToken.value && now < memoryToken.expiresAt - earlyMs) {
    return memoryToken.value;
  }

  const cache = caches.default;
  if (!forceRefresh) {
    const hit = await cache.match(TOKEN_CACHE_KEY);
    if (hit) {
      const saved = await hit.json();
      if (now < saved.expiresAt - earlyMs) {
        memoryToken = saved;
        return saved.value;
      }
    }
  }

  const url = new URL("https://id.twitch.tv/oauth2/token");
  url.searchParams.set("client_id", env.IGDB_CLIENT_ID);
  url.searchParams.set("client_secret", env.IGDB_CLIENT_SECRET);
  url.searchParams.set("grant_type", "client_credentials");
  const res = await fetch(url, { method: "POST" });
  if (!res.ok) throw new Error(`Twitch token request failed with HTTP ${res.status}`);
  const data = await res.json();
  memoryToken = { value: data.access_token, expiresAt: now + data.expires_in * 1000 };

  // Keep it in this data centre's cache so new isolates reuse it.
  const ttl = Math.max(60, data.expires_in - 600);
  await cache.put(
    TOKEN_CACHE_KEY,
    new Response(JSON.stringify(memoryToken), { headers: { "Cache-Control": `max-age=${ttl}` } }),
  );
  return memoryToken.value;
}

function callIgdb(env, endpoint, query, token) {
  return fetch(`${IGDB_BASE}/${endpoint}`, {
    method: "POST",
    headers: {
      "Client-ID": env.IGDB_CLIENT_ID,
      Authorization: `Bearer ${token}`,
      Accept: "application/json",
      "Content-Type": "text/plain",
    },
    body: query,
  });
}


async function uploadImage(request, env) {
  if (!env.IMGBB_API_KEY) {
    return json(503, { error: "Image uploads aren't set up yet." });
  }
  let form;
  try {
    form = await request.formData();
  } catch {
    return json(400, { error: "Send the image as form data." });
  }
  const image = form.get("image");
  const name = String(form.get("name") || "upload").replace(/[^A-Za-z0-9_.-]/g, "_").slice(0, 100);
  if (typeof image !== "string" || !image.length) {
    return json(400, { error: "No image was sent." });
  }
  if (image.length > MAX_IMAGE_BASE64_LENGTH) {
    return json(413, { error: "That image is too large. Use one under 9 MB." });
  }
  const upstreamForm = new FormData();
  upstreamForm.set("image", image);
  upstreamForm.set("name", name);
  const res = await fetch(`https://api.imgbb.com/1/upload?key=${encodeURIComponent(env.IMGBB_API_KEY)}`, {
    method: "POST",
    body: upstreamForm,
  });
  const body = await res.text();
  if (!res.ok) console.warn(`ImgBB upload returned ${res.status}: ${body.slice(0, 300)}`);
  return new Response(body, {
    status: res.status,
    headers: { "Content-Type": "application/json", ...CORS_HEADERS },
  });
}

/** Runs an IGDB query from inside the Worker and returns the parsed JSON. */
async function igdbJson(env, endpoint, query) {
  let token = await getAppToken(env);
  let res = await callIgdb(env, endpoint, query, token);
  if (res.status === 401) {
    token = await getAppToken(env, { forceRefresh: true });
    res = await callIgdb(env, endpoint, query, token);
  }
  if (!res.ok) throw new Error(`IGDB ${endpoint} returned HTTP ${res.status}: ${(await res.text()).slice(0, 200)}`);
  return res.json();
}

// ---------------------------------------------------------------------------

export default {
  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    const url = new URL(request.url);
    const path = url.pathname.replace(/^\/+|\/+$/g, "");
    const steamCtx = { env, json, igdb: (e, q) => igdbJson(env, e, q), callbackUrl: `${url.origin}/steam/callback` };

    // Steam sends the browser back here after sign-in (no Firebase token on this one).
    if (path === "steam/callback" && request.method === "GET") {
      if (!env.STEAM_LINK_SECRET) return json(503, { error: "Steam isn't set up yet." });
      return steam.finishLink(request, steamCtx);
    }

    if (request.method !== "POST") {
      return json(405, { error: "Use POST." });
    }

    const isSteam = path === "steam/start" || path === "steam/library";
    const endpoint = path.split("/")[0];
    const isUpload = endpoint === "upload-image";
    if (!isSteam && !isUpload && !ALLOWED_ENDPOINTS.has(endpoint)) {
      return json(404, { error: `Unknown IGDB endpoint "${endpoint}".` });
    }

    // Only signed-in GameLog users may use the proxy.
    const match = (request.headers.get("Authorization") || "").match(/^Bearer (.+)$/);
    if (!match) return json(401, { error: isUpload ? "Sign in to upload images." : "Sign in to load games." });
    let claims;
    try {
      claims = await verifyFirebaseIdToken(match[1], env.FIREBASE_PROJECT_ID);
    } catch {
      return json(401, { error: "Your session expired. Sign in again." });
    }

    if (isSteam) {
      if (!env.STEAM_API_KEY || !env.STEAM_LINK_SECRET) return json(503, { error: "Steam isn't set up yet." });
      const ctx = { ...steamCtx, uid: claims.sub };
      return path === "steam/start" ? steam.startLink(ctx) : steam.library(request, ctx);
    }

    if (isUpload) return uploadImage(request, env);

    const query = await request.text();
    if (!query.trim() || query.length > MAX_QUERY_LENGTH) {
      return json(400, { error: "The game query is empty or too long." });
    }

    try {
      let token = await getAppToken(env);
      let upstream = await callIgdb(env, endpoint, query, token);
      if (upstream.status === 401) {
        // Token revoked or expired early: get a fresh one and retry once.
        token = await getAppToken(env, { forceRefresh: true });
        upstream = await callIgdb(env, endpoint, query, token);
      }
      const body = await upstream.text();
      if (!upstream.ok) {
        console.warn(`IGDB ${endpoint} returned ${upstream.status}: ${body.slice(0, 300)}`);
      }
      return new Response(body, {
        status: upstream.status,
        headers: { "Content-Type": "application/json", ...CORS_HEADERS },
      });
    } catch (e) {
      console.error(`IGDB proxy failed for ${endpoint}: ${e}`);
      return json(502, { error: "Couldn't reach the game database. Try again." });
    }
  },
};
