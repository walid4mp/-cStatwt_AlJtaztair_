const express = require("express");
const prisma = require("../lib/prisma");
const { auth, isStaff } = require("../lib/auth");
const { USER_SELECT, toUsers, toUser } = require("../lib/users");
const { notify } = require("../lib/notify");
const { asyncHandler, httpError, str } = require("../lib/util");
const { shapePosts, POST_INCLUDE } = require("./posts");
const { hiddenUserIds, blockBetween } = require("../lib/blocks");

const router = express.Router();

router.get("/users/search", auth, asyncHandler(async (req, res) => {
  const q = str(req.query.q, 60);
  if (!q) return res.json([]);
  const profiles = await prisma.sawtAljazairProfile.findMany({
    where: { displayName: { contains: q, mode: "insensitive" } }, select: { userId: true }, take: 30
  });
  const hide = await hiddenUserIds(req.user.id);
  const rows = await prisma.user.findMany({
    where: {
      ...(hide.length ? { id: { notIn: hide } } : {}),
      OR: [
        { username: { contains: q, mode: "insensitive" } },
        { displayName: { contains: q, mode: "insensitive" } },
        { id: { in: profiles.map((p) => p.userId) } }
      ]
    },
    select: USER_SELECT, take: 30
  });
  const shaped = await toUsers(rows);
  // Honour the "show my bio in search" privacy switch.
  res.json(shaped.map((u) => (u.privacy && u.privacy.showBioInSearch === false ? { ...u, bio: null } : u)));
}));

router.get("/users/:id", auth, asyncHandler(async (req, res) => {
  const u = await prisma.user.findUnique({ where: { id: req.params.id }, select: USER_SELECT });
  if (!u) throw httpError(404, "NOT_FOUND", "User not found");
  const bs = await blockBetween(req.user.id, u.id);
  // Someone who blocked the viewer looks like a missing account (staff still see everything).
  if (bs.byOther && !isStaff(req.user)) throw httpError(404, "NOT_FOUND", "User not found");
  const [posts, followers, following, rel] = await Promise.all([
    prisma.post.count({ where: { authorId: u.id, hidden: false } }),
    prisma.follow.count({ where: { followingId: u.id } }),
    prisma.follow.count({ where: { followerId: u.id } }),
    prisma.follow.findUnique({ where: { followerId_followingId: { followerId: req.user.id, followingId: u.id } } })
  ]);
  res.json({
    user: await toUser(u, isStaff(req.user), { self: u.id === req.user.id }),
    stats: { posts, followers, following },
    isFollowing: !!rel,
    isMe: u.id === req.user.id,
    blockedByMe: bs.byMe
  });
}));

router.get("/users/:id/posts", auth, asyncHandler(async (req, res) => {
  if (req.params.id !== req.user.id && !isStaff(req.user)) {
    const bs = await blockBetween(req.user.id, req.params.id);
    if (bs.byMe || bs.byOther) return res.json([]);
  }
  const rows = await prisma.post.findMany({
    where: { authorId: req.params.id, ...(req.params.id === req.user.id || isStaff(req.user) ? {} : { hidden: false }) },
    orderBy: { createdAt: "desc" }, take: 50,
    include: POST_INCLUDE(req.user.id)
  });
  res.json(await shapePosts(rows, req.user.id));
}));

router.post("/follow/:id", auth, asyncHandler(async (req, res) => {
  const followingId = req.params.id;
  if (followingId === req.user.id) throw httpError(400, "INVALID_USER", "Cannot follow yourself");
  const target = await prisma.user.findUnique({ where: { id: followingId }, select: { id: true } });
  if (!target) throw httpError(404, "NOT_FOUND", "User not found");
  const where = { followerId_followingId: { followerId: req.user.id, followingId } };
  const old = await prisma.follow.findUnique({ where });
  if (!old) {
    const bs = await blockBetween(req.user.id, followingId);
    if (bs.byMe || bs.byOther) throw httpError(403, "BLOCKED", "You cannot follow this account");
  }
  if (old) await prisma.follow.delete({ where });
  else {
    await prisma.follow.create({ data: { followerId: req.user.id, followingId } });
    const me = await prisma.user.findUnique({ where: { id: req.user.id }, select: USER_SELECT });
    const [mu] = await toUsers([me]);
    notify(followingId, "follow", { name: mu.name }, { data: { userId: req.user.id } });
  }
  const followers = await prisma.follow.count({ where: { followingId } });
  res.json({ following: !old, followers });
}));

// ---- user-level blocking (hides content both ways, stops follows and messages) ----
router.post("/users/:id/block", auth, asyncHandler(async (req, res) => {
  const blockedId = req.params.id;
  if (blockedId === req.user.id) throw httpError(400, "INVALID_USER", "Cannot block yourself");
  const target = await prisma.user.findUnique({ where: { id: blockedId }, select: { id: true } });
  if (!target) throw httpError(404, "NOT_FOUND", "User not found");
  await prisma.userBlock.upsert({
    where: { blockerId_blockedId: { blockerId: req.user.id, blockedId } },
    create: { blockerId: req.user.id, blockedId }, update: {}
  });
  // Blocking removes follow relations in both directions.
  await prisma.follow.deleteMany({ where: { OR: [{ followerId: req.user.id, followingId: blockedId }, { followerId: blockedId, followingId: req.user.id }] } });
  res.json({ ok: true, blocked: true });
}));

router.delete("/users/:id/block", auth, asyncHandler(async (req, res) => {
  await prisma.userBlock.deleteMany({ where: { blockerId: req.user.id, blockedId: req.params.id } });
  res.json({ ok: true, blocked: false });
}));

router.get("/me/blocks", auth, asyncHandler(async (req, res) => {
  const rows = await prisma.userBlock.findMany({ where: { blockerId: req.user.id }, orderBy: { createdAt: "desc" }, include: { blocked: { select: USER_SELECT } } });
  res.json(await toUsers(rows.map((r) => r.blocked)));
}));

router.get("/users/:id/followers", auth, asyncHandler(async (req, res) => {
  const rows = await prisma.follow.findMany({ where: { followingId: req.params.id }, orderBy: { createdAt: "desc" }, take: 200, include: { follower: { select: USER_SELECT } } });
  res.json(await toUsers(rows.map((r) => r.follower)));
}));

router.get("/users/:id/following", auth, asyncHandler(async (req, res) => {
  const rows = await prisma.follow.findMany({ where: { followerId: req.params.id }, orderBy: { createdAt: "desc" }, take: 200, include: { following: { select: USER_SELECT } } });
  res.json(await toUsers(rows.map((r) => r.following)));
}));

module.exports = router;
