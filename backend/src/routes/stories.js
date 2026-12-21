const express = require("express");
const prisma = require("../lib/prisma");
const upload = require("../lib/upload");
const { auth, isStaff } = require("../lib/auth");
const { storeUpload, sniff } = require("../lib/storage");
const { USER_SELECT, toUsers } = require("../lib/users");
const { hiddenUserIds } = require("../lib/blocks");
const { audit } = require("../lib/audit");
const { asyncHandler, httpError, optStr, rateLimit } = require("../lib/util");

const router = express.Router();
const MB = 1024 * 1024;
const STORY_TTL_MS = 24 * 3600 * 1000;
const storyLimiter = rateLimit({ windowMs: 60 * 60 * 1000, max: 30, key: (req) => (req.user ? req.user.id : req.ip) });

function shapeStory(s, me) {
  return {
    id: s.id, authorId: s.authorId, mediaUrl: s.mediaUrl, mediaType: s.mediaType, caption: s.caption,
    createdAt: s.createdAt, expiresAt: s.expiresAt,
    viewed: !!(s.views && s.views.length),
    viewsCount: s.authorId === me && s._count ? s._count.views : undefined,
    mine: s.authorId === me
  };
}

// Active stories of the viewer and the accounts they follow, grouped by author (viewer first,
// then authors with unseen stories, newest first).
router.get("/stories", auth, asyncHandler(async (req, res) => {
  const me = req.user.id;
  const follows = await prisma.follow.findMany({ where: { followerId: me }, select: { followingId: true } });
  const hide = new Set(await hiddenUserIds(me));
  const authorIds = [me, ...follows.map((f) => f.followingId)].filter((id) => !hide.has(id));
  const rows = await prisma.story.findMany({
    where: { authorId: { in: authorIds }, expiresAt: { gt: new Date() } },
    orderBy: { createdAt: "asc" },
    take: 500,
    include: { views: { where: { viewerId: me }, select: { id: true } }, _count: { select: { views: true } } }
  });
  const byAuthor = new Map();
  for (const s of rows) {
    if (!byAuthor.has(s.authorId)) byAuthor.set(s.authorId, []);
    byAuthor.get(s.authorId).push(shapeStory(s, me));
  }
  const users = await prisma.user.findMany({ where: { id: { in: [...byAuthor.keys()] } }, select: USER_SELECT });
  const shaped = new Map((await toUsers(users)).map((u) => [u.id, u]));
  const groups = [...byAuthor.entries()].map(([id, stories]) => ({
    user: shaped.get(id) || null,
    stories,
    allViewed: stories.every((s) => s.viewed || s.mine),
    latestAt: stories[stories.length - 1].createdAt
  })).filter((g) => g.user);
  groups.sort((a, b) => {
    if (a.user.id === me) return -1;
    if (b.user.id === me) return 1;
    if (a.allViewed !== b.allViewed) return a.allViewed ? 1 : -1;
    return new Date(b.latestAt) - new Date(a.latestAt);
  });
  res.json(groups);
}));

router.post("/stories", auth, storyLimiter, upload.single("media"), asyncHandler(async (req, res) => {
  if (!req.file) throw httpError(400, "MISSING_FIELDS", "A photo or video is required");
  const info = sniff(req.file.buffer);
  const isVideo = !!(info && info.kind === "video");
  const media = await storeUpload(req.file, { kinds: ["image", "video"], ownerId: req.user.id, maxBytes: isVideo ? 30 * MB : 10 * MB });
  const s = await prisma.story.create({
    data: {
      authorId: req.user.id, mediaUrl: media.url, mediaType: media.mediaType,
      caption: optStr(req.body.caption, 300), expiresAt: new Date(Date.now() + STORY_TTL_MS)
    }
  });
  res.status(201).json(shapeStory({ ...s, views: [], _count: { views: 0 } }, req.user.id));
}));

router.post("/stories/:id/view", auth, asyncHandler(async (req, res) => {
  const s = await prisma.story.findUnique({ where: { id: req.params.id }, select: { id: true, authorId: true, expiresAt: true } });
  if (!s || s.expiresAt <= new Date()) throw httpError(404, "NOT_FOUND", "Story not found");
  if (s.authorId !== req.user.id) {
    await prisma.storyView.upsert({
      where: { storyId_viewerId: { storyId: s.id, viewerId: req.user.id } },
      create: { storyId: s.id, viewerId: req.user.id }, update: {}
    });
  }
  res.json({ ok: true });
}));

// Only the author sees who viewed a story.
router.get("/stories/:id/viewers", auth, asyncHandler(async (req, res) => {
  const s = await prisma.story.findUnique({ where: { id: req.params.id }, select: { id: true, authorId: true } });
  if (!s) throw httpError(404, "NOT_FOUND", "Story not found");
  if (s.authorId !== req.user.id) throw httpError(403, "FORBIDDEN", "Forbidden");
  const rows = await prisma.storyView.findMany({ where: { storyId: s.id }, orderBy: { createdAt: "desc" }, take: 500, include: { viewer: { select: USER_SELECT } } });
  const users = await toUsers(rows.map((r) => r.viewer));
  res.json(rows.map((r, i) => ({ user: users[i], viewedAt: r.createdAt })));
}));

router.delete("/stories/:id", auth, asyncHandler(async (req, res) => {
  const s = await prisma.story.findUnique({ where: { id: req.params.id }, select: { id: true, authorId: true } });
  if (!s) throw httpError(404, "NOT_FOUND", "Story not found");
  if (s.authorId !== req.user.id && !isStaff(req.user)) throw httpError(403, "FORBIDDEN", "Forbidden");
  await prisma.story.delete({ where: { id: s.id } });
  if (s.authorId !== req.user.id) await audit(req.user, "STORY_DELETE", "STORY", s.id);
  res.json({ ok: true });
}));

// Housekeeping: remove stories that expired more than a day ago.
async function purgeExpiredStories() {
  try {
    await prisma.story.deleteMany({ where: { expiresAt: { lt: new Date(Date.now() - STORY_TTL_MS) } } });
  } catch (e) { console.error("story purge failed", e.message); }
}
setInterval(purgeExpiredStories, 60 * 60 * 1000).unref();

module.exports = router;
module.exports.purgeExpiredStories = purgeExpiredStories;
