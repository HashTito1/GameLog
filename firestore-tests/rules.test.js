// Tests for ../firestore.rules against the Firestore emulator.
// Each "attack" test is something the old rules allowed.
import { test, before, after, beforeEach } from "node:test";
import { readFileSync } from "node:fs";
import {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} from "@firebase/rules-unit-testing";
import {
  doc, getDoc, getDocs, setDoc, updateDoc, deleteDoc, collection, addDoc, increment, deleteField,
  query, where, orderBy,
} from "firebase/firestore";

let env;
const alice = "alice", bob = "bob", carol = "carol";

before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-gamelog",
    firestore: { rules: readFileSync(new URL("../firestore.rules", import.meta.url), "utf8") },
  });
});
after(async () => env.cleanup());

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, "users", alice), { username: "alice", followers: 0, following: 0, email: "alice@example.com" });
    await setDoc(doc(db, "users", bob), { username: "bob", followers: 0, following: 0 });
    await setDoc(doc(db, "game_ratings", `${alice}_42`), { userId: alice, gameId: "42", rating: 3.5, likedBy: [], likeCount: 0, commentCount: 0 });
    await setDoc(doc(db, "user_ratings", `${alice}_42`), { userId: alice, gameId: "42", rating: 3.5, likedBy: [], likeCount: 0 });
    await setDoc(doc(db, "users", alice, "ratings", "42"), { userId: alice, rating: 3.5, likedBy: [], likeCount: 0, commentCount: 0 });
    await setDoc(doc(db, "users", alice, "library", "42"), { status: "playing" });
    await setDoc(doc(db, "rating_comments", "c1"), { authorId: alice, ratingId: `${alice}_42`, content: "hi", likedBy: [], likeCount: 0 });
    await setDoc(doc(db, "friend_requests", "r1"), { fromUserId: alice, toUserId: bob, status: "pending" });
    await setDoc(doc(db, "admins", "list"), { superAdminId: alice, adminIds: [alice] });
  });
});

const as = (uid) => env.authenticatedContext(uid).firestore();
const anon = () => env.unauthenticatedContext().firestore();

// ---------------------------------------------------------------- profiles
test("signed-out visitors cannot read profiles", async () => {
  await assertFails(getDoc(doc(anon(), "users", alice)));
});
test("signed-in users can read profiles", async () => {
  await assertSucceeds(getDoc(doc(as(bob), "users", alice)));
});
test("a new profile cannot store an email", async () => {
  await assertFails(setDoc(doc(as(carol), "users", carol), { username: "carol", email: "c@example.com" }));
  await assertSucceeds(setDoc(doc(as(carol), "users", carol), { username: "carol" }));
});
test("you can edit your profile, keep or remove an old email, but not add one", async () => {
  await assertSucceeds(updateDoc(doc(as(alice), "users", alice), { bio: "hello" }));
  await assertFails(updateDoc(doc(as(bob), "users", bob), { email: "b@example.com" }));
  await assertSucceeds(updateDoc(doc(as(alice), "users", alice), { email: deleteField() }));
});
test("ATTACK: editing someone else's profile is blocked", async () => {
  await assertFails(updateDoc(doc(as(bob), "users", alice), { username: "hacked" }));
});
test("following someone may bump their follower count by one, no more", async () => {
  await assertSucceeds(updateDoc(doc(as(bob), "users", alice), { followers: increment(1) }));
  await assertFails(updateDoc(doc(as(bob), "users", alice), { followers: increment(50) }));
});
test("libraries stay private", async () => {
  await assertSucceeds(getDoc(doc(as(alice), "users", alice, "library", "42")));
  await assertFails(getDoc(doc(as(bob), "users", alice, "library", "42")));
});

// ----------------------------------------------------------------- ratings
for (const path of [["game_ratings", `${alice}_42`], ["user_ratings", `${alice}_42`], ["users", alice, "ratings", "42"]]) {
  const where = path.join("/");
  test(`ATTACK: changing someone else's rating is blocked (${where})`, async () => {
    await assertFails(updateDoc(doc(as(bob), ...path), { rating: 0.5 }));
  });
  test(`ATTACK: deleting someone else's rating is blocked (${where})`, async () => {
    await assertFails(deleteDoc(doc(as(bob), ...path)));
  });
  test(`liking someone's rating works (${where})`, async () => {
    await assertSucceeds(updateDoc(doc(as(bob), ...path), { likedBy: [bob], likeCount: 1 }));
  });
  test(`ATTACK: liking on someone else's behalf is blocked (${where})`, async () => {
    await assertFails(updateDoc(doc(as(bob), ...path), { likedBy: [carol], likeCount: 1 }));
    await assertFails(updateDoc(doc(as(bob), ...path), { likedBy: [bob], likeCount: 99 }));
  });
  test(`you can edit and delete your own rating (${where})`, async () => {
    await assertSucceeds(updateDoc(doc(as(alice), ...path), { rating: 4 }));
    await assertSucceeds(deleteDoc(doc(as(alice), ...path)));
  });
}
test("ATTACK: creating a rating under someone else's name is blocked", async () => {
  await assertFails(setDoc(doc(as(bob), "game_ratings", `${alice}_7`), { userId: alice, rating: 1 }));
  await assertFails(setDoc(doc(as(bob), "game_ratings", `${alice}_7`), { userId: bob, rating: 1 }));
  await assertSucceeds(setDoc(doc(as(bob), "game_ratings", `${bob}_7`), { userId: bob, rating: 1 }));
});
test("commenting can bump a rating's comment count by one", async () => {
  await assertSucceeds(updateDoc(doc(as(bob), "game_ratings", `${alice}_42`), { commentCount: increment(1) }));
});

// ---------------------------------------------------------------- comments
test("ATTACK: editing someone else's comment is blocked; liking it works", async () => {
  await assertFails(updateDoc(doc(as(bob), "rating_comments", "c1"), { content: "changed" }));
  await assertSucceeds(updateDoc(doc(as(bob), "rating_comments", "c1"), { likedBy: [bob], likeCount: 1 }));
});
test("ATTACK: posting a comment as someone else is blocked", async () => {
  await assertFails(addDoc(collection(as(bob), "rating_comments"), { authorId: alice, content: "x" }));
  await assertSucceeds(addDoc(collection(as(bob), "rating_comments"), { authorId: bob, content: "x" }));
});

// ----------------------------------------------------------------- friends
test("ATTACK: creating a friendship between two other people is blocked", async () => {
  await assertFails(setDoc(doc(as(carol), "friends", `${alice}_${bob}`), { userId1: alice, userId2: bob }));
  await assertSucceeds(setDoc(doc(as(bob), "friends", `${alice}_${bob}`), { userId1: alice, userId2: bob }));
});
test("ATTACK: sending a friend request as someone else is blocked", async () => {
  await assertFails(addDoc(collection(as(carol), "friend_requests"), { fromUserId: alice, toUserId: bob, status: "pending" }));
  await assertSucceeds(addDoc(collection(as(carol), "friend_requests"), { fromUserId: carol, toUserId: bob, status: "pending" }));
});
test("only the recipient can accept a request", async () => {
  await assertFails(updateDoc(doc(as(alice), "friend_requests", "r1"), { status: "accepted" }));
  await assertFails(updateDoc(doc(as(carol), "friend_requests", "r1"), { status: "accepted" }));
  await assertSucceeds(updateDoc(doc(as(bob), "friend_requests", "r1"), { status: "accepted" }));
});
test("ATTACK: reading other people's friend requests is blocked", async () => {
  await assertFails(getDoc(doc(as(carol), "friend_requests", "r1")));
});

// ----------------------------------------------------- follows & notifications
test("following adds only yourself to someone's followers", async () => {
  await assertSucceeds(setDoc(doc(as(bob), "users", alice, "followers", bob), { userId: bob }));
  await assertFails(setDoc(doc(as(bob), "users", alice, "followers", carol), { userId: carol }));
  await assertFails(setDoc(doc(as(bob), "users", alice, "following", carol), { userId: carol }));
});
test("notifications: others can send signed as themselves, never read yours", async () => {
  await assertSucceeds(addDoc(collection(as(bob), "users", alice, "notifications"), { fromUserId: bob, type: "follow_rating" }));
  await assertFails(addDoc(collection(as(bob), "users", alice, "notifications"), { fromUserId: carol, type: "follow_rating" }));
  await assertFails(getDoc(doc(as(bob), "users", alice, "notifications", "n1")));
});

// ------------------------------------------------------------------- admins
test("ATTACK: nobody can create or take over the admin list", async () => {
  await assertFails(setDoc(doc(as(bob), "admins", "list2"), { superAdminId: bob, adminIds: [bob] }));
  await assertFails(updateDoc(doc(as(bob), "admins", "list"), { adminIds: [alice, bob] }));
  await assertFails(updateDoc(doc(as(alice), "admins", "list"), { superAdminId: bob }));
  await assertSucceeds(updateDoc(doc(as(alice), "admins", "list"), { adminIds: [alice, bob] }));
});
test("admins can remove someone else's comment", async () => {
  await assertSucceeds(deleteDoc(doc(as(alice), "rating_comments", "c1")));
});
test("ATTACK: anything not listed is closed", async () => {
  await assertFails(setDoc(doc(as(bob), "rating_interactions", "x"), { a: 1 }));
  await assertFails(setDoc(doc(as(bob), "followers", "x"), { a: 1 }));
});

// ------------------------------------------------------ the app's real queries
// Queries are checked differently from single reads, so test the ones the
// app actually runs.
test("query: requests sent to me / sent by me", async () => {
  const q = (db, field, uid) => getDocs(query(collection(db, "friend_requests"), where(field, "==", uid), where("status", "==", "pending")));
  await assertSucceeds(q(as(bob), "toUserId", bob));
  await assertSucceeds(q(as(alice), "fromUserId", alice));
  await assertFails(q(as(carol), "toUserId", bob));
});
test("query: friends, ratings feeds, comments, my notifications", async () => {
  await assertSucceeds(getDocs(query(collection(as(bob), "friends"), where("userId1", "==", bob))));
  await assertSucceeds(getDocs(query(collection(as(bob), "game_ratings"), where("userId", "in", [alice]))));
  await assertSucceeds(getDocs(query(collection(as(bob), "rating_comments"), where("ratingId", "==", `${alice}_42`))));
  await assertSucceeds(getDocs(query(collection(as(alice), "users", alice, "notifications"), orderBy("createdAt", "desc"))));
  await assertFails(getDocs(collection(as(bob), "users", alice, "notifications")));
  await assertSucceeds(getDocs(query(collection(as(bob), "users"), where("username", "==", "alice"))));
  await assertSucceeds(getDocs(collection(as(bob), "users", alice, "ratings")));
});
test("query: legacy library entries are only yours", async () => {
  await assertSucceeds(getDocs(query(collection(as(alice), "user_library"), where("userId", "==", alice))));
  await assertFails(getDocs(collection(as(alice), "user_library")));
});

// --------------------------------------------- the rating save, as the app does it
test("saving a rating on a game not yet on your shelf succeeds", async () => {
  const db = as(bob);
  const { writeBatch, serverTimestamp } = await import("firebase/firestore");
  const batch = writeBatch(db);
  const rating = { id: `${bob}_99`, userId: bob, gameId: "99", rating: 3.5, createdAt: serverTimestamp() };
  batch.set(doc(db, "users", bob, "ratings", "99"), rating, { merge: true });
  batch.set(doc(db, "user_ratings", `${bob}_99`), rating, { merge: true });
  batch.set(doc(db, "users", bob, "library", "99"), { id: `${bob}_99`, userId: bob, gameId: "99", userRating: 3.5 }, { merge: true });
  batch.set(doc(db, "user_library", `${bob}_99`), { id: `${bob}_99`, userId: bob, gameId: "99", userRating: 3.5 }, { merge: true });
  await assertSucceeds(batch.commit());
  await assertSucceeds(setDoc(doc(db, "game_ratings", `${bob}_99`), rating, { merge: true }));
});
test("the old library write without userId was refused (the bug)", async () => {
  await assertFails(setDoc(doc(as(bob), "user_library", `${bob}_98`), { userRating: 3.5 }, { merge: true }));
});

// -------------------------------- editing a rating saved by an older app version
async function seedLegacy(owner, gameId) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    // Older versions wrote these without a userId field.
    await setDoc(doc(db, "user_library", `${owner}_${gameId}`), { userRating: 2 });
    await setDoc(doc(db, "user_ratings", `${owner}_${gameId}`), { gameId, rating: 2 });
    await setDoc(doc(db, "game_ratings", `${owner}_${gameId}`), { gameId, rating: 2 });
    await setDoc(doc(db, "users", owner, "ratings", gameId), { rating: 2 });
  });
}
test("editing a rating saved before userId was stored succeeds", async () => {
  await seedLegacy(bob, "77");
  const db = as(bob);
  const { writeBatch } = await import("firebase/firestore");
  const batch = writeBatch(db);
  const rating = { id: `${bob}_77`, userId: bob, gameId: "77", rating: 4.5 };
  batch.set(doc(db, "users", bob, "ratings", "77"), rating, { merge: true });
  batch.set(doc(db, "user_ratings", `${bob}_77`), rating, { merge: true });
  batch.set(doc(db, "users", bob, "library", "77"), { id: `${bob}_77`, userId: bob, gameId: "77", userRating: 4.5 }, { merge: true });
  batch.set(doc(db, "user_library", `${bob}_77`), { id: `${bob}_77`, userId: bob, gameId: "77", userRating: 4.5 }, { merge: true });
  await assertSucceeds(batch.commit());
  await assertSucceeds(setDoc(doc(db, "game_ratings", `${bob}_77`), rating, { merge: true }));
});
test("you can read and delete your own old entries", async () => {
  await seedLegacy(bob, "77");
  await assertSucceeds(getDoc(doc(as(bob), "user_library", `${bob}_77`)));
  await assertSucceeds(deleteDoc(doc(as(bob), "game_ratings", `${bob}_77`)));
  await assertSucceeds(deleteDoc(doc(as(bob), "user_ratings", `${bob}_77`)));
});
test("ATTACK: someone else's old entries stay closed", async () => {
  await seedLegacy(bob, "77");
  await assertFails(getDoc(doc(as(carol), "user_library", `${bob}_77`)));
  await assertFails(setDoc(doc(as(carol), "user_library", `${bob}_77`), { userId: carol, userRating: 1 }, { merge: true }));
  await assertFails(setDoc(doc(as(carol), "game_ratings", `${bob}_77`), { userId: carol, rating: 1 }, { merge: true }));
  await assertFails(deleteDoc(doc(as(carol), "user_ratings", `${bob}_77`)));
  // Claiming an old entry still has to stamp your own userId on it.
  await assertFails(setDoc(doc(as(bob), "game_ratings", `${bob}_77`), { userId: alice, rating: 1 }, { merge: true }));
});

// --------------------------------------------------------------- Steam import
test("you can save and read your own Steam connection", async () => {
  const ref = doc(as(bob), "users", bob, "private", "steam");
  await assertSucceeds(setDoc(ref, { steamId: "76561197960287930", linkToken: "t" }));
  await assertSucceeds(getDoc(ref));
  await assertSucceeds(deleteDoc(ref));
});
test("ATTACK: someone else's Steam connection stays private", async () => {
  await env.withSecurityRulesDisabled((ctx) =>
    setDoc(doc(ctx.firestore(), "users", bob, "private", "steam"), { steamId: "76561197960287930", linkToken: "t" }),
  );
  await assertFails(getDoc(doc(as(carol), "users", bob, "private", "steam")));
  await assertFails(setDoc(doc(as(carol), "users", bob, "private", "steam"), { steamId: "1", linkToken: "x" }));
  await assertFails(deleteDoc(doc(as(carol), "users", bob, "private", "steam")));
  await assertFails(getDoc(doc(anon(), "users", bob, "private", "steam")));
});
test("importing Steam games writes both library copies with hours", async () => {
  const db = as(bob);
  const { writeBatch } = await import("firebase/firestore");
  const batch = writeBatch(db);
  const entry = { id: `${bob}_1942`, userId: bob, gameId: "1942", status: "completed", steamAppId: 292030, steamMinutes: 6120 };
  batch.set(doc(db, "users", bob, "library", "1942"), entry, { merge: true });
  batch.set(doc(db, "user_library", `${bob}_1942`), entry, { merge: true });
  await assertSucceeds(batch.commit());
  // Updating hours later on an existing entry.
  await assertSucceeds(setDoc(doc(db, "user_library", `${bob}_1942`), { userId: bob, steamMinutes: 7000 }, { merge: true }));
});
