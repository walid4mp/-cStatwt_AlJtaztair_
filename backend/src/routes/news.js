const express = require("express");
const prisma = require("../lib/prisma");
const upload = require("../lib/upload");
const { auth, staff, isStaff } = require("../lib/auth");
const { storeUpload } = require("../lib/storage");
const { notifyMany, activeUserIds } = require("../lib/notify");
const { audit } = require("../lib/audit");
const { asyncHandler, httpError, clampInt, str, optStr, bool, parseDate } = require("../lib/util");

const router = express.Router();

const CATEGORIES = ["NATIONAL", "INTERNATIONAL", "WILAYA", "SPORTS", "ECONOMY", "POLITICS", "CULTURE", "TECH", "HEALTH"];

function shapeNews(n, me) {
  return {
    id: n.id, title: n.title, summary: n.summary, body: n.body, category: n.category, wilaya: n.wilaya,
    sourceName: n.sourceName, sourceUrl: n.sourceUrl, imageUrl: n.imageUrl, videoUrl: n.videoUrl,
    breaking: n.breaking, published: n.published, publishedAt: n.publishedAt, updatedAt: n.updatedAt, views: n.views,
    savedByMe: !!(me && n.saves && n.saves.length)
  };
}

const INCLUDE = (me) => ({ saves: { where: { userId: me }, select: { id: true } } });

function listWhere(q, staffView) {
  const and = [];
  if (!staffView || q.all !== "1") and.push({ published: true, publishedAt: { lte: new Date() } });
  if (CATEGORIES.includes(String(q.category))) and.push({ category: String(q.category) });
  if (q.wilaya) and.push({ wilaya: String(q.wilaya) });
  if (q.breaking === "1") and.push({ breaking: true });
  const t = str(q.q, 80);
  if (t) and.push({ OR: [{ title: { contains: t, mode: "insensitive" } }, { summary: { contains: t, mode: "insensitive" } }, { body: { contains: t, mode: "insensitive" } }] });
  const before = parseDate(q.before);
  if (before) and.push({ publishedAt: { lt: before } });
  return { AND: and };
}

router.get("/news/categories", (_req, res) => res.json(CATEGORIES));

router.get("/news", auth, asyncHandler(async (req, res) => {
  const rows = await prisma.newsArticle.findMany({
    where: listWhere(req.query, isStaff(req.user)), orderBy: [{ publishedAt: "desc" }], take: clampInt(req.query.limit, 20, 50),
    include: INCLUDE(req.user.id)
  });
  res.json(rows.map((n) => shapeNews(n, req.user.id)));
}));

router.get("/news/:id", auth, asyncHandler(async (req, res) => {
  const n = await prisma.newsArticle.findUnique({ where: { id: req.params.id }, include: INCLUDE(req.user.id) });
  if (!n || ((!n.published || n.publishedAt > new Date()) && !isStaff(req.user))) throw httpError(404, "NOT_FOUND", "Article not found");
  prisma.newsArticle.update({ where: { id: n.id }, data: { views: { increment: 1 } } }).catch(() => {});
  res.json(shapeNews(n, req.user.id));
}));

router.post("/news/:id/save", auth, asyncHandler(async (req, res) => {
  const n = await prisma.newsArticle.findUnique({ where: { id: req.params.id }, select: { id: true, published: true } });
  if (!n || !n.published) throw httpError(404, "NOT_FOUND", "Article not found");
  const where = { userId_newsId: { userId: req.user.id, newsId: n.id } };
  const old = await prisma.newsSave.findUnique({ where });
  if (old) await prisma.newsSave.delete({ where });
  else await prisma.newsSave.create({ data: { userId: req.user.id, newsId: n.id } });
  res.json({ saved: !old });
}));

router.get("/me/saved-news", auth, asyncHandler(async (req, res) => {
  const rows = await prisma.newsArticle.findMany({
    where: { published: true, saves: { some: { userId: req.user.id } } }, orderBy: { publishedAt: "desc" }, take: 100,
    include: INCLUDE(req.user.id)
  });
  res.json(rows.map((n) => shapeNews(n, req.user.id)));
}));

// ---------------------------------------------------------------- staff management
function readArticle(body, { partial = false } = {}) {
  const data = {};
  const set = (k, v) => { if (v !== undefined) data[k] = v; };
  if (!partial || body.title !== undefined) {
    const title = str(body.title, 200);
    if (!title) throw httpError(400, "MISSING_FIELDS", "Title is required");
    data.title = title;
  }
  if (!partial || body.body !== undefined) {
    const b = str(body.body, 20000);
    if (!b) throw httpError(400, "MISSING_FIELDS", "Body is required");
    data.body = b;
  }
  // A news item must always name a real source: articles are never published without attribution.
  if (!partial || body.sourceName !== undefined) {
    const src = str(body.sourceName, 120);
    if (!src) throw httpError(400, "SOURCE_REQUIRED", "The news source is required");
    data.sourceName = src;
  }
  if (!partial || body.category !== undefined) {
    const c = String(body.category || "").toUpperCase();
    if (!CATEGORIES.includes(c)) throw httpError(400, "INVALID_CATEGORY", "Invalid category");
    data.category = c;
  }
  if (body.sourceUrl !== undefined) {
    const u = optStr(body.sourceUrl, 500);
    if (u && !/^https?:\/\//i.test(u)) throw httpError(400, "INVALID_URL", "Source URL must start with http(s)://");
    data.sourceUrl = u;
  }
  if (body.summary !== undefined) set("summary", optStr(body.summary, 600));
  if (body.wilaya !== undefined) set("wilaya", optStr(body.wilaya, 60));
  if (body.breaking !== undefined) set("breaking", bool(body.breaking));
  if (body.published !== undefined) set("published", bool(body.published));
  if (body.publishedAt !== undefined) { const d = parseDate(body.publishedAt); if (d) data.publishedAt = d; }
  if (bool(body.removeImage)) data.imageUrl = null;
  if (bool(body.removeVideo)) data.videoUrl = null;
  if (data.category === "WILAYA" && !(data.wilaya || body.wilaya)) throw httpError(400, "MISSING_FIELDS", "Wilaya is required for regional news");
  return data;
}

async function attachMedia(req, data) {
  const img = req.files && req.files.image && req.files.image[0];
  const vid = req.files && req.files.video && req.files.video[0];
  if (img) data.imageUrl = (await storeUpload(img, { kinds: ["image"], ownerId: req.user.id, maxBytes: 10 * 1024 * 1024 })).url;
  if (vid) data.videoUrl = (await storeUpload(vid, { kinds: ["video"], ownerId: req.user.id })).url;
}

async function announceBreaking(n) {
  if (!n.breaking || !n.published || n.publishedAt > new Date()) return 0;
  const ids = await activeUserIds();
  // Language-neutral title (source name); the client prefixes its own localized "Breaking" label.
  return notifyMany(ids, { type: "news", title: `🔴 ${n.sourceName}`, body: n.title, data: { newsId: n.id } });
}

const media = upload.fields([{ name: "image", maxCount: 1 }, { name: "video", maxCount: 1 }]);

router.get("/admin/news", auth, staff, asyncHandler(async (req, res) => {
  const rows = await prisma.newsArticle.findMany({
    where: listWhere({ ...req.query, all: "1" }, true), orderBy: { publishedAt: "desc" }, take: clampInt(req.query.limit, 30, 100),
    include: INCLUDE(req.user.id)
  });
  res.json(rows.map((n) => shapeNews(n, req.user.id)));
}));

router.post("/admin/news", auth, staff, media, asyncHandler(async (req, res) => {
  const data = readArticle(req.body);
  await attachMedia(req, data);
  const n = await prisma.newsArticle.create({ data: { ...data, createdById: req.user.id }, include: INCLUDE(req.user.id) });
  await audit(req.user, "NEWS_CREATE", "NEWS", n.id, n.title);
  const notified = bool(req.body.notify) ? await announceBreaking(n) : 0;
  res.status(201).json({ ...shapeNews(n, req.user.id), notified });
}));

router.patch("/admin/news/:id", auth, staff, media, asyncHandler(async (req, res) => {
  const old = await prisma.newsArticle.findUnique({ where: { id: req.params.id }, select: { id: true } });
  if (!old) throw httpError(404, "NOT_FOUND", "Article not found");
  const data = readArticle(req.body, { partial: true });
  await attachMedia(req, data);
  const n = await prisma.newsArticle.update({ where: { id: old.id }, data, include: INCLUDE(req.user.id) });
  await audit(req.user, "NEWS_UPDATE", "NEWS", n.id, Object.keys(data).join(","));
  const notified = bool(req.body.notify) ? await announceBreaking(n) : 0;
  res.json({ ...shapeNews(n, req.user.id), notified });
}));

router.delete("/admin/news/:id", auth, staff, asyncHandler(async (req, res) => {
  const n = await prisma.newsArticle.findUnique({ where: { id: req.params.id }, select: { id: true, title: true } });
  if (!n) throw httpError(404, "NOT_FOUND", "Article not found");
  await prisma.newsArticle.delete({ where: { id: n.id } });
  await audit(req.user, "NEWS_DELETE", "NEWS", n.id, n.title);
  res.json({ ok: true });
}));

module.exports = router;
module.exports.CATEGORIES = CATEGORIES;
