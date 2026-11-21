// Tests for Firebase ID token verification, using a locally generated key
// in place of Google's. Run with: npm test
import { test } from "node:test";
import assert from "node:assert/strict";
import { verifyFirebaseIdToken } from "../src/index.js";

const PROJECT = "gamelog-app-95a2e";
const NOW = Date.UTC(2026, 10, 21, 12, 0, 0);

const b64url = (bytes) =>
  Buffer.from(bytes).toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const enc = (obj) => b64url(new TextEncoder().encode(JSON.stringify(obj)));

const { privateKey, publicKey } = await crypto.subtle.generateKey(
  { name: "RSASSA-PKCS1-v1_5", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" },
  true,
  ["sign", "verify"],
);
const publicJwk = { ...(await crypto.subtle.exportKey("jwk", publicKey)), kid: "test-key" };
const getKeys = async () => [publicJwk];

async function sign(claims, header = { alg: "RS256", kid: "test-key", typ: "JWT" }) {
  const h = enc(header);
  const p = enc(claims);
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", privateKey, new TextEncoder().encode(`${h}.${p}`));
  return `${h}.${p}.${b64url(new Uint8Array(sig))}`;
}

const now = Math.floor(NOW / 1000);
const good = {
  iss: `https://securetoken.google.com/${PROJECT}`,
  aud: PROJECT,
  sub: "user-123",
  iat: now - 60,
  exp: now + 3600,
};

test("accepts a valid token", async () => {
  const claims = await verifyFirebaseIdToken(await sign(good), PROJECT, getKeys, NOW);
  assert.equal(claims.sub, "user-123");
});

test("rejects a tampered payload", async () => {
  const [h, , s] = (await sign(good)).split(".");
  const forged = `${h}.${enc({ ...good, sub: "someone-else" })}.${s}`;
  await assert.rejects(verifyFirebaseIdToken(forged, PROJECT, getKeys, NOW), /bad signature/);
});

test("rejects an expired token", async () => {
  const t = await sign({ ...good, iat: now - 7200, exp: now - 3600 });
  await assert.rejects(verifyFirebaseIdToken(t, PROJECT, getKeys, NOW), /expired/);
});

test("rejects a token for another Firebase project", async () => {
  const t = await sign({ ...good, aud: "other-project", iss: "https://securetoken.google.com/other-project" });
  await assert.rejects(verifyFirebaseIdToken(t, PROJECT, getKeys, NOW), /wrong audience/);
});

test("rejects the wrong issuer", async () => {
  const t = await sign({ ...good, iss: "https://evil.example.com" });
  await assert.rejects(verifyFirebaseIdToken(t, PROJECT, getKeys, NOW), /wrong issuer/);
});

test("rejects an unknown signing key", async () => {
  const t = await sign(good, { alg: "RS256", kid: "not-a-google-key" });
  await assert.rejects(verifyFirebaseIdToken(t, PROJECT, getKeys, NOW), /unknown signing key/);
});

test("rejects an unsigned token", async () => {
  const t = `${enc({ alg: "none", kid: "test-key" })}.${enc(good)}.`;
  await assert.rejects(verifyFirebaseIdToken(t, PROJECT, getKeys, NOW), /unexpected token header/);
});

test("rejects garbage", async () => {
  await assert.rejects(verifyFirebaseIdToken("not-a-jwt", PROJECT, getKeys, NOW), /malformed/);
});
