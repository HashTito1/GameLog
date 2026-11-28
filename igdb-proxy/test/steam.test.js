// Tests for Steam linking: signed tokens, the OpenID check and IGDB matching.
// Steam and IGDB are replaced with local fakes. Run with: npm test
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  signToken,
  readToken,
  buildLoginUrl,
  verifyOpenIdResponse,
  matchIgdbGames,
  fetchSteamLibrary,
  isOnlineGame,
  findOnlineGames,
} from "../src/steam.js";

const SECRET = "test-secret-test-secret-test-secret-1234";
const CALLBACK = "https://gamelog-igdb.example.workers.dev/steam/callback";
const STEAM_ID = "76561197960287930";

test("a signed token reads back", async () => {
  const t = await signToken({ t: "link", uid: "u1", sid: STEAM_ID }, SECRET);
  assert.deepEqual(await readToken(t, SECRET, "link"), { t: "link", uid: "u1", sid: STEAM_ID });
});

test("ATTACK: editing the Steam ID in a token breaks it", async () => {
  const t = await signToken({ t: "link", uid: "u1", sid: STEAM_ID }, SECRET);
  const [, sig] = t.split(".");
  const forged = Buffer.from(JSON.stringify({ t: "link", uid: "u1", sid: "76561198000000000" }))
    .toString("base64url");
  await assert.rejects(readToken(`${forged}.${sig}`, SECRET, "link"), /bad signature/);
});

test("ATTACK: a token signed with another secret is refused", async () => {
  const t = await signToken({ t: "link", uid: "u1", sid: STEAM_ID }, "another-secret-another-secret-another");
  await assert.rejects(readToken(t, SECRET, "link"), /bad signature/);
});

test("ATTACK: a sign-in state can't be used as a link token", async () => {
  const t = await signToken({ t: "state", uid: "u1", exp: 9e9 }, SECRET);
  await assert.rejects(readToken(t, SECRET, "link"), /wrong token type/);
});

test("an expired sign-in state is refused", async () => {
  const t = await signToken({ t: "state", uid: "u1", exp: 1000 }, SECRET);
  await assert.rejects(readToken(t, SECRET, "state", 2000 * 1000), /expired/);
});

// Simulates Steam sending the browser back to the callback.
function steamResponse({ state = "s1", claimed = `https://steamcommunity.com/openid/id/${STEAM_ID}`, ...over } = {}) {
  const loginUrl = new URL(buildLoginUrl(CALLBACK, state));
  const p = new URLSearchParams({ state });
  p.set("openid.ns", "http://specs.openid.net/auth/2.0");
  p.set("openid.mode", "id_res");
  p.set("openid.op_endpoint", "https://steamcommunity.com/openid/login");
  p.set("openid.claimed_id", claimed);
  p.set("openid.identity", claimed);
  p.set("openid.return_to", loginUrl.searchParams.get("openid.return_to"));
  p.set("openid.response_nonce", "2026-11-28T12:00:00Zabc");
  p.set("openid.assoc_handle", "1234567890");
  p.set("openid.signed", "signed,op_endpoint,claimed_id,identity,return_to,response_nonce,assoc_handle");
  p.set("openid.sig", "sig=");
  for (const [k, v] of Object.entries(over)) p.set(k, v);
  return p;
}
const steamSays = (valid) => async (url, init) => {
  assert.equal(url, "https://steamcommunity.com/openid/login");
  assert.match(init.body, /openid.mode=check_authentication/);
  return new Response(`ns:http://specs.openid.net/auth/2.0\nis_valid:${valid}\n`);
};

test("a confirmed Steam sign-in gives the Steam ID", async () => {
  assert.equal(await verifyOpenIdResponse(steamResponse(), CALLBACK, steamSays(true)), STEAM_ID);
});

test("ATTACK: a sign-in Steam doesn't confirm is refused", async () => {
  await assert.rejects(verifyOpenIdResponse(steamResponse(), CALLBACK, steamSays(false)), /didn't confirm/);
});

test("ATTACK: a response meant for another site is refused", async () => {
  const p = steamResponse({ "openid.return_to": "https://evil.example.com/cb?state=s1" });
  await assert.rejects(verifyOpenIdResponse(p, CALLBACK, steamSays(true)), /wrong return address/);
});

test("ATTACK: swapping the state from another sign-in is refused", async () => {
  const p = steamResponse();
  p.set("state", "someone-elses-state");
  await assert.rejects(verifyOpenIdResponse(p, CALLBACK, steamSays(true)), /state doesn't match/);
});

test("ATTACK: a non-Steam provider is refused", async () => {
  const p = steamResponse({ "openid.op_endpoint": "https://evil.example.com/openid" });
  await assert.rejects(verifyOpenIdResponse(p, CALLBACK, steamSays(true)), /wrong provider/);
});

test("a cancelled sign-in says so", async () => {
  const p = steamResponse({ "openid.mode": "cancel" });
  await assert.rejects(verifyOpenIdResponse(p, CALLBACK, steamSays(true)), /cancelled/);
});

test("Steam apps are matched to IGDB games in batches", async () => {
  const queries = [];
  const igdb = async (endpoint, q) => {
    if (endpoint === "external_game_sources") return [{ id: 1, name: "Steam" }];
    queries.push(q);
    assert.equal(endpoint, "external_games");
    return [{ game: 1942, uid: "292030" }, { game: 7346, uid: "1245620" }];
  };
  const ids = Array.from({ length: 450 }, (_, i) => i + 1).concat([292030, 1245620]);
  const m = await matchIgdbGames(ids, igdb);
  assert.equal(queries.length, 2);
  assert.match(queries[0], /external_game_source = 1/);
  assert.equal(m.get(292030), 1942);
  assert.equal(m.get(1245620), 7346);
  assert.equal(m.get(1), undefined);
});

test("a private Steam library is reported as private", async () => {
  const fake = async (url) =>
    new Response(
      JSON.stringify(
        String(url).includes("GetOwnedGames")
          ? { response: {} }
          : { response: { players: [{ personaname: "Gabe", avatarfull: "a.jpg", profileurl: "p" }] } },
      ),
    );
  const lib = await fetchSteamLibrary({ STEAM_API_KEY: "k" }, STEAM_ID, fake);
  assert.equal(lib.private, true);
  assert.equal(lib.profile.name, "Gabe");
  assert.deepEqual(lib.games, []);
});

test("Steam playtime comes through in minutes", async () => {
  const fake = async (url) =>
    new Response(
      JSON.stringify(
        String(url).includes("GetOwnedGames")
          ? { response: { game_count: 1, games: [{ appid: 292030, name: "The Witcher 3", playtime_forever: 6120, playtime_2weeks: 90, rtime_last_played: 1764000000 }] } }
          : { response: { players: [] } },
      ),
    );
  const lib = await fetchSteamLibrary({ STEAM_API_KEY: "k" }, STEAM_ID, fake);
  assert.equal(lib.private, false);
  assert.deepEqual(lib.games[0], { appId: 292030, name: "The Witcher 3", minutes: 6120, minutes2w: 90, lastPlayed: 1764000000 });
});

// Real IGDB data for these games (checked 2026-11-28).
const IGDB_SAMPLES = {
  "Apex Legends": [{ game_modes: [2, 3, 6], genres: [5, 24], multiplayer_modes: [{ onlinemax: 60, onlinecoopmax: 3 }] }, true],
  "Counter-Strike 2": [{ game_modes: [1, 2], genres: [5, 24], multiplayer_modes: [{ onlinemax: 99, onlinecoopmax: 99, campaigncoop: true }] }, true],
  "Dota 2": [{ game_modes: [2, 3], genres: [15, 36], multiplayer_modes: [{ onlinecoopmax: 10 }] }, true],
  "Team Fortress 2": [{ game_modes: [2, 3], genres: [5], multiplayer_modes: [{ onlinemax: 32, onlinecoopmax: 32 }] }, true],
  "Rocket League": [{ game_modes: [1, 2, 3, 4], genres: [10, 14, 32], multiplayer_modes: [{ onlinemax: 8, onlinecoopmax: 4 }] }, true],
  "Rust": [{ game_modes: [2, 3, 5], genres: [5, 12, 31, 32] }, true],
  "Destiny 2": [{ game_modes: [1, 2, 3, 5], genres: [5, 12, 31], multiplayer_modes: [{ onlinemax: 16, campaigncoop: true }] }, true],
  "The Witcher 3": [{ game_modes: [1], genres: [12, 31] }, false],
  "Elden Ring": [{ game_modes: [1, 2, 3], genres: [12, 31], multiplayer_modes: [{ onlinemax: 3, onlinecoopmax: 3, campaigncoop: true }] }, false],
  "Dark Souls III": [{ game_modes: [1, 2, 3], genres: [12, 31], multiplayer_modes: [{ onlinemax: 6 }] }, false],
  "Monster Hunter: World": [{ game_modes: [1, 2, 3], genres: [12, 25, 31], multiplayer_modes: [{ onlinemax: 16, onlinecoopmax: 4, campaigncoop: true }] }, false],
  "It Takes Two": [{ game_modes: [2, 3, 4], genres: [8, 9, 31], multiplayer_modes: [{ onlinecoopmax: 2, campaigncoop: true }] }, false],
  "Stardew Valley": [{ game_modes: [1, 2, 3], genres: [12, 13, 15, 31, 32], multiplayer_modes: [{ onlinecoopmax: 4 }] }, false],
};
for (const [name, [game, expected]] of Object.entries(IGDB_SAMPLES)) {
  test(`${name} is ${expected ? "" : "not "}an online game`, () => {
    assert.equal(isOnlineGame(game), expected);
  });
}
test("a game with no details is not an online game", () => {
  assert.equal(isOnlineGame(undefined), false);
});

test("game modes are looked up in batches", async () => {
  const seen = [];
  const igdb = async (endpoint, q) => {
    assert.equal(endpoint, "games");
    seen.push(q);
    return [{ id: 730, game_modes: [2, 3], genres: [5] }, { id: 1942, game_modes: [1] }];
  };
  const ids = Array.from({ length: 450 }, (_, i) => i + 1).concat([730, 1942]);
  const online = await findOnlineGames(ids, igdb);
  assert.equal(seen.length, 2);
  assert.equal(online.has(730), true);
  assert.equal(online.has(1942), false);
});
