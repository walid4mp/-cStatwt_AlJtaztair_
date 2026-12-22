// End-to-end API tests against a real PostgreSQL database.
// Run: DATABASE_URL=postgresql://... npx prisma db push && npm test
// The tests create uniquely named accounts and never delete pre-existing data.
const { test, before, after } = require("node:test");
const assert = require("node:assert/strict");

const RUN = Date.now().toString(36);
const ADMIN = { email: `admin_${RUN}@test.local`, password: "AdminPass!234" };
process.env.PORT = process.env.TEST_PORT || "4917";
process.env.STORAGE_MODE = "db";
process.env.ADMIN_SEED_EMAIL = ADMIN.email;
process.env.ADMIN_SEED_PASSWORD = ADMIN.password;
process.env.ADMIN_SEED_USERNAME = `admin_${RUN}`;

const { server, start } = require("../src/server");
const prisma = require("../src/lib/prisma");
const BASE = `http://127.0.0.1:${process.env.PORT}`;

// 1x1 PNG
const PNG = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==", "base64");

async function call(method, path, { token, body, form } = {}) {
  const headers = {};
  if (token) headers.Authorization = `Bearer ${token}`;
  let payload;
  if (form) payload = form;
  else if (body !== undefined) { headers["Content-Type"] = "application/json"; payload = JSON.stringify(body); }
  const r = await fetch(BASE + path, { method, headers, body: payload });
  const text = await r.text();
  let data = text;
  try { data = JSON.parse(text); } catch { /* html/csv */ }
  return { status: r.status, data, headers: r.headers };
}

async function register(tag) {
  const u = { username: `u_${tag}_${RUN}`, email: `${tag}_${RUN}@test.local`, password: "secret123", name: `User ${tag}`, wilaya: "وهران" };
  const r = await call("POST", "/auth/register", { body: u });
  assert.equal(r.status, 201, JSON.stringify(r.data));
  return { ...u, token: r.data.token, id: r.data.user.id };
}

let A, B, C, admin;

before(async () => {
  await start();
  await new Promise((res) => (server.listening ? res() : server.once("listening", res)));
  A = await register("a");
  B = await register("b");
  C = await register("c");
  const r = await call("POST", "/auth/login", { body: { email: ADMIN.email, password: ADMIN.password } });
  assert.equal(r.status, 200, JSON.stringify(r.data));
  assert.equal(r.data.user.role, "ADMIN");
  admin = { token: r.data.token, id: r.data.user.id };
});

after(async () => {
  server.close();
  await prisma.$disconnect();
  setTimeout(() => process.exit(0), 200).unref();
});

test("health and version", async () => {
  const h = await call("GET", "/health");
  assert.equal(h.status, 200);
  assert.equal(h.data.database, "ok");
  assert.equal((await call("GET", "/version")).data.version, "2.2.0");
});

test("auth: validation, duplicates, wrong password, unauthenticated access", async () => {
  assert.equal((await call("POST", "/auth/register", { body: { username: "x", email: "bad", password: "1" } })).status, 400);
  const dup = await call("POST", "/auth/register", { body: { username: A.username, email: `other_${RUN}@t.local`, password: "secret123" } });
  assert.equal(dup.status, 409);
  assert.equal(dup.data.code, "USERNAME_TAKEN");
  const dupMail = await call("POST", "/auth/register", { body: { username: `other_${RUN}`, email: A.email.toUpperCase(), password: "secret123" } });
  assert.equal(dupMail.status, 409);
  assert.equal(dupMail.data.code, "EMAIL_TAKEN", "email clash is detected case-insensitively");
  assert.equal((await call("POST", "/auth/login", { body: { email: A.email, password: "nope" } })).data.code, "INVALID_CREDENTIALS");
  assert.equal((await call("POST", "/auth/login", { body: { email: A.username, password: A.password } })).status, 200, "login by username");
  assert.equal((await call("GET", "/me")).status, 401);
  assert.equal((await call("GET", "/me", { token: "garbage" })).data.code, "INVALID_TOKEN");
});

test("sign-up flow: stored in DB, hashed password, login, logout, session restore", async () => {
  const u = { username: `flow_${RUN}`, email: `flow_${RUN}@test.local`, password: "flowpass1", name: "Flow User", wilaya: "قسنطينة", language: "fr" };
  const reg = await call("POST", "/auth/register", { body: u });
  assert.equal(reg.status, 201, JSON.stringify(reg.data));
  assert.ok(reg.data.token);
  // persisted with the submitted values, password never stored in clear
  const row = await prisma.user.findUnique({ where: { email: u.email } });
  assert.ok(row, "user row exists");
  assert.equal(row.username, u.username);
  assert.equal(row.displayName, u.name);
  assert.notEqual(row.passwordHash, u.password);
  assert.match(row.passwordHash, /^\$2[aby]\$12\$/, "bcrypt hash");
  const prof = await prisma.sawtAljazairProfile.findUnique({ where: { userId: row.id } });
  assert.equal(prof.wilaya, u.wilaya);
  assert.equal(prof.language, "fr");
  // "logout" is client-side (token dropped); a fresh login must work
  const login = await call("POST", "/auth/login", { body: { email: u.email, password: u.password } });
  assert.equal(login.status, 200);
  assert.equal(login.data.user.id, row.id);
  // reopening the app = calling /me with the stored token
  const me = await call("GET", "/me", { token: login.data.token });
  assert.equal(me.status, 200);
  assert.equal(me.data.user.username, u.username);
  assert.equal((await call("POST", "/auth/login", { body: { email: u.email, password: "wrongpass" } })).status, 401);
  assert.equal((await call("POST", "/auth/login", { body: { email: `nobody_${RUN}@test.local`, password: "x123456" } })).data.code, "INVALID_CREDENTIALS");
});

test("password change accepts app field names and revokes old sessions", async () => {
  const u = await register("pw");
  const r = await call("POST", "/me/password", { token: u.token, body: { currentPassword: u.password, newPassword: "newsecret9" } });
  assert.equal(r.status, 200, JSON.stringify(r.data));
  assert.ok(r.data.token, "fresh token returned");
  assert.equal((await call("GET", "/me", { token: u.token })).data.code, "SESSION_REVOKED");
  assert.equal((await call("GET", "/me", { token: r.data.token })).status, 200);
  assert.equal((await call("POST", "/auth/login", { body: { email: u.email, password: "newsecret9" } })).status, 200);
});

test("password reset rejects bad codes", async () => {
  assert.equal((await call("POST", "/auth/forgot", { body: { email: A.email } })).data.ok, true);
  const r = await call("POST", "/auth/reset", { body: { email: A.email, code: "000000x", password: "whatever1" } });
  assert.equal(r.data.code, "INVALID_CODE");
});

let postId;
test("posts: create with image, edit, like, save, feed, share page", async () => {
  const form = new FormData();
  form.append("title", "عنوان <script>");
  form.append("body", "Hello Algeria");
  form.append("media", new Blob([PNG], { type: "image/png" }), "x.png");
  const r = await call("POST", "/posts", { token: A.token, form });
  assert.equal(r.status, 201, JSON.stringify(r.data));
  assert.equal(r.data.mediaType, "IMAGE");
  postId = r.data.id;
  const media = await fetch(BASE + r.data.mediaUrl);
  assert.equal(media.headers.get("content-type"), "image/png");

  assert.equal((await call("PATCH", `/posts/${postId}`, { token: B.token, body: { body: "hack" } })).status, 403);
  const e = await call("PATCH", `/posts/${postId}`, { token: A.token, body: { body: "Edited body" } });
  assert.equal(e.data.body, "Edited body");
  assert.ok(e.data.editedAt);

  const like = await call("POST", `/posts/${postId}/like`, { token: B.token });
  assert.deepEqual(like.data, { liked: true, likesCount: 1 });
  assert.equal((await call("POST", `/posts/${postId}/save`, { token: B.token })).data.saved, true);
  const saved = await call("GET", "/me/saved", { token: B.token });
  assert.ok(saved.data.some((p) => p.id === postId));
  const feed = await call("GET", "/feed?scope=all", { token: B.token });
  assert.ok(feed.data.find((p) => p.id === postId).likedByMe);

  const share = await call("GET", `/p/${postId}`);
  assert.equal(share.status, 200);
  assert.ok(!share.data.includes("<script>"), "html escaped");
  assert.ok(share.data.includes("&lt;script&gt;"));
  assert.equal((await call("GET", "/p/doesnotexist")).status, 404);
});

test("comments: replies are threaded, editing is owner-only, notifications sent", async () => {
  const c1 = await call("POST", `/posts/${postId}/comments`, { token: B.token, body: { body: "first" } });
  assert.equal(c1.status, 201);
  const r1 = await call("POST", `/posts/${postId}/comments`, { token: C.token, body: { body: "reply", parentId: c1.data.id } });
  assert.equal(r1.data.parentId, c1.data.id);
  const r2 = await call("POST", `/posts/${postId}/comments`, { token: A.token, body: { body: "reply to reply", parentId: r1.data.id } });
  assert.equal(r2.data.parentId, c1.data.id, "flattened to root");
  assert.equal((await call("POST", `/posts/${postId}/comments`, { token: A.token, body: { body: "x", parentId: "nope" } })).status, 400);
  assert.equal((await call("PATCH", `/comments/${c1.data.id}`, { token: C.token, body: { body: "hijack" } })).status, 403);
  assert.equal((await call("PATCH", `/comments/${c1.data.id}`, { token: B.token, body: { body: "edited" } })).data.body, "edited");
  const list = await call("GET", `/posts/${postId}/comments`, { token: A.token });
  assert.equal(list.data.length, 3);
  await new Promise((r) => setTimeout(r, 300));
  const nB = await call("GET", "/notifications", { token: B.token });
  assert.ok(nB.data.some((n) => n.type === "reply"), "B notified of reply");
});

test("follow, stories, viewers", async () => {
  assert.equal((await call("POST", `/follow/${A.id}`, { token: C.token })).data.following, true);
  const form = new FormData();
  form.append("caption", "story!");
  form.append("media", new Blob([PNG]), "s.png");
  const s = await call("POST", "/stories", { token: A.token, form });
  assert.equal(s.status, 201, JSON.stringify(s.data));
  const empty = new FormData();
  assert.equal((await call("POST", "/stories", { token: A.token, form: empty })).status, 400);
  const groups = await call("GET", "/stories", { token: C.token });
  const g = groups.data.find((x) => x.user.id === A.id);
  assert.ok(g && g.stories.length === 1 && !g.allViewed);
  assert.equal((await call("POST", `/stories/${s.data.id}/view`, { token: C.token })).status, 200);
  const after = await call("GET", "/stories", { token: C.token });
  assert.ok(after.data.find((x) => x.user.id === A.id).allViewed);
  assert.equal((await call("GET", `/stories/${s.data.id}/viewers`, { token: C.token })).status, 403);
  const v = await call("GET", `/stories/${s.data.id}/viewers`, { token: A.token });
  assert.equal(v.data[0].user.id, C.id);
  assert.equal((await call("DELETE", `/stories/${s.data.id}`, { token: C.token })).status, 403);
  assert.equal((await call("DELETE", `/stories/${s.data.id}`, { token: A.token })).status, 200);
});

test("user blocking hides content, profile, follows and messages", async () => {
  const conv = await call("POST", "/conversations", { token: A.token, body: { userId: B.id } });
  assert.equal(conv.status, 200);
  assert.equal((await call("POST", `/conversations/${conv.data.id}/messages`, { token: A.token, body: { body: "salam" } })).status, 201);

  assert.equal((await call("POST", `/users/${A.id}/block`, { token: B.token })).data.blocked, true);
  const feed = await call("GET", "/feed?scope=all&limit=50", { token: B.token });
  assert.ok(!feed.data.some((p) => p.author.id === A.id), "blocked author hidden from blocker");
  assert.equal((await call("GET", `/users/${B.id}`, { token: A.token })).status, 404, "blocker invisible to blocked");
  assert.equal((await call("GET", `/posts/${postId}`, { token: B.token })).status, 404);
  assert.equal((await call("POST", `/follow/${B.id}`, { token: A.token })).data.code, "BLOCKED");
  const send = await call("POST", `/conversations/${conv.data.id}/messages`, { token: A.token, body: { body: "hi" } });
  assert.equal(send.data.code, "BLOCKED");
  const search = await call("GET", `/users/search?q=${encodeURIComponent(A.username)}`, { token: B.token });
  assert.equal(search.data.length, 0);
  const list = await call("GET", "/me/blocks", { token: B.token });
  assert.equal(list.data[0].id, A.id);

  await call("DELETE", `/users/${A.id}/block`, { token: B.token });
  assert.equal((await call("POST", `/conversations/${conv.data.id}/messages`, { token: A.token, body: { body: "again" } })).status, 201);
});

test("message privacy: NOBODY and FOLLOWING", async () => {
  const p = await call("PATCH", "/me/profile", { token: C.token, form: (() => { const f = new FormData(); f.append("messagePrivacy", "NOBODY"); return f; })() });
  assert.equal(p.data.user.privacy.messagePrivacy, "NOBODY");
  assert.equal((await call("POST", "/conversations", { token: B.token, body: { userId: C.id } })).data.code, "MESSAGES_DISABLED");
  const f2 = new FormData(); f2.append("messagePrivacy", "FOLLOWING");
  await call("PATCH", "/me/profile", { token: C.token, form: f2 });
  assert.equal((await call("POST", "/conversations", { token: B.token, body: { userId: C.id } })).data.code, "MESSAGES_FOLLOWING_ONLY");
  // C follows A (earlier test) -> A may write to C
  assert.equal((await call("POST", "/conversations", { token: A.token, body: { userId: C.id } })).status, 200);
  assert.equal((await call("POST", "/conversations", { token: admin.token, body: { userId: C.id } })).status, 200, "staff exempt");
});

test("video feed only returns video posts", async () => {
  const r = await call("GET", "/videos", { token: A.token });
  assert.equal(r.status, 200);
  assert.ok(r.data.every((p) => p.mediaType === "VIDEO"));
});

let newsId;
test("news: staff-only management, mandatory source, listing, save, share", async () => {
  const bad = { title: "T", body: "B", category: "NATIONAL", sourceName: "APS" };
  assert.equal((await call("POST", "/admin/news", { token: A.token, body: bad })).status, 403, "users cannot publish news");
  const noSrc = await call("POST", "/admin/news", { token: admin.token, body: { ...bad, sourceName: "" } });
  assert.equal(noSrc.data.code, "SOURCE_REQUIRED");
  assert.equal((await call("POST", "/admin/news", { token: admin.token, body: { ...bad, category: "WILAYA" } })).status, 400);
  const ok = await call("POST", "/admin/news", { token: admin.token, body: { ...bad, title: `news ${RUN}`, breaking: true, sourceUrl: "https://example.org/a" } });
  assert.equal(ok.status, 201, JSON.stringify(ok.data));
  newsId = ok.data.id;
  const draft = await call("POST", "/admin/news", { token: admin.token, body: { ...bad, title: `draft ${RUN}`, published: false } });
  const list = await call("GET", "/news?category=NATIONAL", { token: A.token });
  assert.ok(list.data.some((n) => n.id === newsId));
  assert.ok(!list.data.some((n) => n.id === draft.data.id), "drafts hidden from users");
  assert.equal((await call("GET", `/news/${draft.data.id}`, { token: A.token })).status, 404);
  assert.ok((await call("GET", "/news?breaking=1", { token: A.token })).data.every((n) => n.breaking));
  assert.equal((await call("POST", `/news/${newsId}/save`, { token: A.token })).data.saved, true);
  assert.ok((await call("GET", "/me/saved-news", { token: A.token })).data.some((n) => n.id === newsId));
  assert.equal((await call("GET", `/n/${newsId}`)).status, 200);
  assert.equal((await call("GET", `/n/${draft.data.id}`)).status, 404);
  const upd = await call("PATCH", `/admin/news/${newsId}`, { token: admin.token, body: { summary: "short" } });
  assert.equal(upd.data.summary, "short");
  assert.equal((await call("DELETE", `/admin/news/${draft.data.id}`, { token: admin.token })).status, 200);
});

test("ads: admin-only creation, scheduling and targeting", async () => {
  assert.equal((await call("POST", "/admin/ads", { token: A.token, body: { title: "x" } })).status, 403);
  const ad = await call("POST", "/admin/ads", { token: admin.token, body: { title: `ad ${RUN}`, linkUrl: "https://example.org", placement: "FEED", wilaya: "وهران" } });
  assert.equal(ad.status, 201, JSON.stringify(ad.data));
  const future = await call("POST", "/admin/ads", { token: admin.token, body: { title: `future ${RUN}`, startsAt: new Date(Date.now() + 864e5).toISOString() } });
  const seen = await call("GET", `/ads?placement=FEED&wilaya=${encodeURIComponent("وهران")}&limit=20`, { token: A.token });
  assert.ok(seen.data.some((a) => a.id === ad.data.id));
  assert.ok(!seen.data.some((a) => a.id === future.data.id), "not started yet");
  const other = await call("GET", `/ads?placement=FEED&wilaya=${encodeURIComponent("الجزائر")}&limit=20`, { token: A.token });
  assert.ok(!other.data.some((a) => a.id === ad.data.id), "wilaya targeting");
  await call("POST", `/ads/${ad.data.id}/click`, { token: A.token });
  const all = await call("GET", "/admin/ads", { token: admin.token });
  assert.equal(all.data.find((a) => a.id === ad.data.id).clicks, 1);
  assert.equal((await call("POST", "/admin/ads", { token: admin.token, body: { title: "bad", linkUrl: "javascript:alert(1)" } })).data.code, "INVALID_URL");
});

test("reports: creation, privacy of coordinates, moderation", async () => {
  const f = new FormData();
  for (const [k, v] of Object.entries({ type: "مدني", title: "حفرة", description: "طريق", wilaya: "وهران", latitude: "35.69712", longitude: "-0.63084" })) f.append(k, v);
  const r = await call("POST", "/reports", { token: A.token, form: f });
  assert.equal(r.status, 201);
  assert.equal(r.data.latitude, 35.69712, "owner sees exact location");
  assert.equal((await call("GET", `/reports/${r.data.id}`, { token: B.token })).status, 404, "pending report hidden from others");
  assert.equal((await call("PATCH", `/reports/${r.data.id}/status`, { token: B.token, body: { status: "VERIFIED" } })).status, 403);
  assert.equal((await call("PATCH", `/reports/${r.data.id}/status`, { token: admin.token, body: { status: "VERIFIED" } })).data.status, "VERIFIED");
  const pub = await call("GET", `/reports/${r.data.id}`, { token: B.token });
  assert.equal(pub.data.latitude, 35.7, "public coordinates rounded");
  assert.equal(pub.data.approximate, true);
});

test("admin: permissions, stats, comments, missing records map to 404", async () => {
  assert.equal((await call("GET", "/admin/stats", { token: A.token })).status, 403);
  const s = await call("GET", "/admin/stats", { token: admin.token });
  assert.equal(s.status, 200);
  for (const k of ["users", "posts", "comments", "news", "activeStories", "activeAds", "bannedUsers"]) assert.equal(typeof s.data[k], "number", k);
  const c = await call("GET", "/admin/comments?q=edited", { token: admin.token });
  assert.ok(c.data.length >= 1);
  assert.equal((await call("PATCH", "/admin/posts/nonexistent", { token: admin.token, body: { hidden: true } })).status, 404);
  assert.equal((await call("PATCH", `/admin/users/${A.id}`, { token: B.token, body: { banned: true } })).status, 403);
});

test("admin ban blocks the account immediately; reset password revokes sessions", async () => {
  const u = await register("ban");
  assert.equal((await call("PATCH", `/admin/users/${u.id}`, { token: admin.token, body: { banned: true, bannedReason: "spam" } })).status, 200);
  assert.equal((await call("GET", "/me", { token: u.token })).data.code, "BANNED");
  assert.equal((await call("POST", "/auth/login", { body: { email: u.email, password: u.password } })).data.code, "BANNED");
  await call("PATCH", `/admin/users/${u.id}`, { token: admin.token, body: { banned: false } });
  const login = await call("POST", "/auth/login", { body: { email: u.email, password: u.password } });
  assert.equal(login.status, 200);
  const temp = await call("POST", `/admin/users/${u.id}/reset-password`, { token: admin.token });
  assert.ok(temp.data.tempPassword);
  assert.equal((await call("GET", "/me", { token: login.data.token })).data.code, "SESSION_REVOKED");
  assert.equal((await call("POST", "/auth/login", { body: { email: u.email, password: temp.data.tempPassword } })).status, 200);
});

test("uploads: non-media bytes are rejected", async () => {
  const f = new FormData();
  f.append("body", "x");
  f.append("media", new Blob([Buffer.from("#!/bin/sh\necho pwned\n".repeat(4))]), "evil.jpg");
  const r = await call("POST", "/posts", { token: A.token, form: f });
  assert.equal(r.status, 415);
});

test("account deletion requires the password", async () => {
  const u = await register("del");
  assert.equal((await call("DELETE", "/me", { token: u.token, body: { password: "wrong" } })).status, 403);
  assert.equal((await call("DELETE", "/me", { token: u.token, body: { password: u.password } })).status, 200);
  assert.equal((await call("GET", "/me", { token: u.token })).status, 401);
});
