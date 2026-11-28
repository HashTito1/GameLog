/**
 * Steam linking and library import for GameLog.
 *
 * Linking (proves the person owns the Steam account, using Steam's own sign-in):
 *   1. App:   POST /steam/start            (Firebase token)  -> { url }
 *   2. App opens `url` in a browser; the person signs in on steamcommunity.com.
 *   3. Steam: GET  /steam/callback?state=… (OpenID response)
 *      The Worker checks the response with Steam, then redirects to
 *      gamelog://steam-linked?token=…&steamId=…  (or ?error=…)
 *   The token is signed with STEAM_LINK_SECRET and names both the Firebase
 *   user and the Steam ID, so it can't be reused by another GameLog account.
 *
 * Library:
 *   App:   POST /steam/library  { "linkToken": "…" }  (Firebase token)
 *   -> { steamId, profile, private, games: [{ appId, name, minutes, minutes2w,
 *        lastPlayed, igdbId, online }] }
 *   `online` is true for games that are played online with others and never
 *   really finish (MMOs, battle royales, multiplayer-only games).
 *
 * Secrets: STEAM_API_KEY (from steamcommunity.com/dev/apikey), STEAM_LINK_SECRET
 */

const STEAM_OPENID = "https://steamcommunity.com/openid/login";
const STEAM_API = "https://api.steampowered.com";
const APP_CALLBACK = "gamelog://steam-linked";
const STATE_TTL_SECONDS = 10 * 60;
const CLAIMED_ID_RE = /^https:\/\/steamcommunity\.com\/openid\/id\/(\d{17})$/;
const IGDB_BATCH = 400;
// IGDB's ID for Steam in external_game_sources, looked up by name once per isolate.
let steamSourceId = null;

// ---------------------------------------------------------------------------
// Signed tokens: base64url(json) + "." + base64url(HMAC-SHA256)
// ---------------------------------------------------------------------------

const b64url = (bytes) => {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};
const fromB64url = (s) => {
  const bin = atob(s.replace(/-/g, "+").replace(/_/g, "/") + "===".slice((s.length + 3) % 4));
  return Uint8Array.from(bin, (c) => c.charCodeAt(0));
};

async function hmacKey(secret) {
  if (!secret || secret.length < 32) throw new Error("STEAM_LINK_SECRET is missing or too short");
  return crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, [
    "sign",
    "verify",
  ]);
}

export async function signToken(payload, secret) {
  const body = b64url(new TextEncoder().encode(JSON.stringify(payload)));
  const sig = await crypto.subtle.sign("HMAC", await hmacKey(secret), new TextEncoder().encode(body));
  return `${body}.${b64url(new Uint8Array(sig))}`;
}

/** Returns the payload if the signature is good, the type matches and it hasn't expired. */
export async function readToken(token, secret, type, nowMs = Date.now()) {
  const [body, sig, extra] = String(token || "").split(".");
  if (!body || !sig || extra !== undefined) throw new Error("malformed token");
  let ok = false;
  try {
    ok = await crypto.subtle.verify("HMAC", await hmacKey(secret), fromB64url(sig), new TextEncoder().encode(body));
  } catch (e) {
    if (String(e).includes("STEAM_LINK_SECRET")) throw e;
  }
  if (!ok) throw new Error("bad signature");
  const payload = JSON.parse(new TextDecoder().decode(fromB64url(body)));
  if (payload.t !== type) throw new Error("wrong token type");
  if (payload.exp && payload.exp < Math.floor(nowMs / 1000)) throw new Error("expired");
  return payload;
}

// ---------------------------------------------------------------------------
// Steam OpenID 2.0
// ---------------------------------------------------------------------------

export function buildLoginUrl(callbackUrl, state) {
  const returnTo = `${callbackUrl}?state=${encodeURIComponent(state)}`;
  const url = new URL(STEAM_OPENID);
  url.searchParams.set("openid.ns", "http://specs.openid.net/auth/2.0");
  url.searchParams.set("openid.mode", "checkid_setup");
  url.searchParams.set("openid.return_to", returnTo);
  url.searchParams.set("openid.realm", new URL(callbackUrl).origin);
  url.searchParams.set("openid.identity", "http://specs.openid.net/auth/2.0/identifier_select");
  url.searchParams.set("openid.claimed_id", "http://specs.openid.net/auth/2.0/identifier_select");
  return url.toString();
}

/**
 * Checks Steam's OpenID response (the callback URL's query) with Steam and
 * returns the 17-digit Steam ID. Throws if anything doesn't match.
 */
export async function verifyOpenIdResponse(params, callbackUrl, fetchFn = fetch) {
  if (params.get("openid.mode") !== "id_res") throw new Error("sign-in was cancelled");
  if (params.get("openid.op_endpoint") !== STEAM_OPENID) throw new Error("wrong provider");
  const returnTo = params.get("openid.return_to") || "";
  if (!returnTo.startsWith(`${callbackUrl}?`)) throw new Error("wrong return address");
  if (returnTo !== `${callbackUrl}?state=${encodeURIComponent(params.get("state") || "")}`) {
    throw new Error("state doesn't match");
  }
  const claimed = params.get("openid.claimed_id") || "";
  const m = claimed.match(CLAIMED_ID_RE);
  if (!m || params.get("openid.identity") !== claimed) throw new Error("no Steam ID in the response");

  const check = new URLSearchParams();
  for (const [k, v] of params) if (k.startsWith("openid.")) check.set(k, v);
  check.set("openid.mode", "check_authentication");
  const res = await fetchFn(STEAM_OPENID, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: check.toString(),
  });
  const text = await res.text();
  if (!res.ok || !/^is_valid\s*:\s*true\s*$/m.test(text)) throw new Error("Steam didn't confirm the sign-in");
  return m[1];
}

// ---------------------------------------------------------------------------
// Steam Web API
// ---------------------------------------------------------------------------

async function steamGet(env, path, params, fetchFn) {
  const url = new URL(`${STEAM_API}/${path}`);
  url.searchParams.set("key", env.STEAM_API_KEY);
  for (const [k, v] of Object.entries(params)) url.searchParams.set(k, String(v));
  const res = await fetchFn(url);
  if (!res.ok) throw new Error(`Steam ${path.split("/")[1]} returned HTTP ${res.status}`);
  return res.json();
}

export async function fetchSteamLibrary(env, steamId, fetchFn = fetch) {
  const [owned, summary] = await Promise.all([
    steamGet(
      env,
      "IPlayerService/GetOwnedGames/v1/",
      { steamid: steamId, include_appinfo: 1, include_played_free_games: 1, format: "json" },
      fetchFn,
    ),
    steamGet(env, "ISteamUser/GetPlayerSummaries/v2/", { steamids: steamId }, fetchFn),
  ]);
  const player = summary?.response?.players?.[0];
  const list = owned?.response?.games;
  return {
    profile: player ? { name: player.personaname, avatar: player.avatarfull, url: player.profileurl } : null,
    // Steam sends an empty response when "Game details" isn't public.
    private: !Array.isArray(list),
    games: (list || []).map((g) => ({
      appId: g.appid,
      name: g.name || `App ${g.appid}`,
      minutes: g.playtime_forever || 0,
      minutes2w: g.playtime_2weeks || 0,
      lastPlayed: g.rtime_last_played || 0,
    })),
  };
}

/** Maps Steam app IDs to IGDB game IDs. `igdb(endpoint, query)` returns parsed JSON. */
export async function matchIgdbGames(appIds, igdb) {
  if (steamSourceId === null) {
    const sources = await igdb("external_game_sources", 'fields id,name; where name = "Steam"; limit 5;');
    const steam = (sources || []).find((s) => String(s.name).toLowerCase() === "steam");
    if (!steam) throw new Error("IGDB has no Steam external game source");
    steamSourceId = steam.id;
  }
  const out = new Map();
  for (let i = 0; i < appIds.length; i += IGDB_BATCH) {
    const batch = appIds.slice(i, i + IGDB_BATCH).map((id) => `"${Number(id)}"`);
    const rows = await igdb(
      "external_games",
      `fields game,uid; where external_game_source = ${steamSourceId} & uid = (${batch.join(",")}); limit 500;`,
    );
    for (const r of rows || []) if (r.game && !out.has(Number(r.uid))) out.set(Number(r.uid), r.game);
  }
  return out;
}

// IGDB game modes: 1 single player, 2 multiplayer, 5 MMO, 6 battle royale.
// IGDB genres: 4 fighting, 5 shooter, 10 racing, 14 sport, 36 MOBA.
const LOBBY_GENRES = new Set([4, 5, 10, 14, 36]);

/**
 * True for games people keep playing online rather than finish: MMOs and
 * battle royales, multiplayer-only games (not co-op story games), MOBAs, and
 * shooters, sports, racing and fighting games with big online lobbies.
 * Takes an IGDB game with game_modes, genres and multiplayer_modes.
 */
export function isOnlineGame(game) {
  const modes = new Set(game?.game_modes || []);
  const genres = new Set(game?.genres || []);
  const mm = game?.multiplayer_modes || [];
  const lobby = Math.max(0, ...mm.map((m) => Math.max(m.onlinemax || 0, m.onlinecoopmax || 0)));
  const storyCoop = mm.some((m) => m.campaigncoop);
  if (modes.has(5) || modes.has(6)) return true;
  if (genres.has(36)) return true;
  if (modes.has(2) && !modes.has(1) && !storyCoop) return true;
  if (modes.has(2) && lobby >= 8 && [...genres].some((g) => LOBBY_GENRES.has(g))) return true;
  return false;
}

/** Returns the set of IGDB game IDs that are online multiplayer games. */
export async function findOnlineGames(gameIds, igdb) {
  const out = new Set();
  const ids = [...new Set(gameIds)];
  for (let i = 0; i < ids.length; i += IGDB_BATCH) {
    const batch = ids.slice(i, i + IGDB_BATCH).map(Number);
    const rows = await igdb(
      "games",
      "fields game_modes,genres,multiplayer_modes.onlinemax,multiplayer_modes.onlinecoopmax,multiplayer_modes.campaigncoop; " +
        `where id = (${batch.join(",")}); limit 500;`,
    );
    for (const r of rows || []) if (isOnlineGame(r)) out.add(r.id);
  }
  return out;
}

// ---------------------------------------------------------------------------
// Route handlers. `ctx` = { env, json, uid (when signed in), igdb, callbackUrl }
// ---------------------------------------------------------------------------

export async function startLink(ctx) {
  const state = await signToken(
    { t: "state", uid: ctx.uid, exp: Math.floor(Date.now() / 1000) + STATE_TTL_SECONDS },
    ctx.env.STEAM_LINK_SECRET,
  );
  return ctx.json(200, { url: buildLoginUrl(ctx.callbackUrl, state) });
}

function backToApp(query) {
  return new Response(null, { status: 302, headers: { Location: `${APP_CALLBACK}?${new URLSearchParams(query)}` } });
}

export async function finishLink(request, ctx) {
  const params = new URL(request.url).searchParams;
  try {
    const state = await readToken(params.get("state"), ctx.env.STEAM_LINK_SECRET, "state");
    const steamId = await verifyOpenIdResponse(params, ctx.callbackUrl);
    const token = await signToken({ t: "link", uid: state.uid, sid: steamId }, ctx.env.STEAM_LINK_SECRET);
    return backToApp({ token, steamId });
  } catch (e) {
    console.warn(`Steam link failed: ${e.message}`);
    const cancelled = e.message === "sign-in was cancelled";
    const expired = e.message === "expired";
    return backToApp({
      error: cancelled
        ? "Steam sign-in was cancelled."
        : expired
          ? "That took too long. Try connecting Steam again."
          : "Couldn't confirm your Steam sign-in. Try again.",
    });
  }
}

export async function library(request, ctx) {
  let body;
  try {
    body = await request.json();
  } catch {
    return ctx.json(400, { error: "Send the Steam link token as JSON." });
  }
  let link;
  try {
    link = await readToken(body?.linkToken, ctx.env.STEAM_LINK_SECRET, "link");
  } catch {
    return ctx.json(401, { error: "Connect your Steam account again." });
  }
  if (link.uid !== ctx.uid) return ctx.json(403, { error: "That Steam account is linked to a different GameLog account." });

  try {
    const lib = await fetchSteamLibrary(ctx.env, link.sid);
    const matches = lib.games.length ? await matchIgdbGames(lib.games.map((g) => g.appId), ctx.igdb) : new Map();
    for (const g of lib.games) g.igdbId = matches.get(g.appId) ?? null;
    let online = new Set();
    try {
      online = await findOnlineGames([...matches.values()], ctx.igdb);
    } catch (e) {
      console.warn(`Couldn't check game modes: ${e}`); // import still works without it
    }
    for (const g of lib.games) g.online = g.igdbId != null && online.has(g.igdbId);
    lib.games.sort((a, b) => b.minutes - a.minutes);
    return ctx.json(200, { steamId: link.sid, ...lib });
  } catch (e) {
    console.error(`Steam library failed: ${e}`);
    return ctx.json(502, { error: "Couldn't load your Steam library. Try again." });
  }
}
