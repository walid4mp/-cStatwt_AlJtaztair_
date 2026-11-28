const express = require("express");
const prisma = require("../lib/prisma");
const { auth, staff, adminOnly, invalidate } = require("../lib/auth");
const { notify, notifyStaff } = require("../lib/notify");
const { audit } = require("../lib/audit");
const { coverPermission } = require("../lib/cover");
const { toUsers, USER_SELECT } = require("../lib/users");
const { asyncHandler, httpError, clampInt, optStr, bool } = require("../lib/util");

const router = express.Router();
const KINDS = ["GIF", "VIDEO", "BOTH"];

// ------------------------------------------------------------------ user side
router.get("/me/cover-permission", auth, asyncHandler(async (req, res) => {
  const [perm, pending, last] = await Promise.all([
    coverPermission(req.user),
    prisma.coverRequest.findFirst({ where: { userId: req.user.id, status: "PENDING" } }),
    prisma.coverRequest.findFirst({ where: { userId: req.user.id }, orderBy: { createdAt: "desc" } })
  ]);
  res.json({ ...perm, pending: !!pending, lastRequest: last });
}));

router.post("/me/cover-requests", auth, asyncHandler(async (req, res) => {
  const kind = String(req.body.kind || "BOTH").toUpperCase();
  if (!KINDS.includes(kind)) throw httpError(400, "INVALID_KIND", "Invalid kind");
  const perm = await coverPermission(req.user);
  if (perm.allowGif && perm.allowVideo) throw httpError(409, "ALREADY_ALLOWED", "Already allowed");
  const open = await prisma.coverRequest.findFirst({ where: { userId: req.user.id, status: "PENDING" } });
  if (open) throw httpError(409, "REQUEST_PENDING", "A request is already pending");
  const row = await prisma.coverRequest.create({ data: { userId: req.user.id, kind, reason: optStr(req.body.reason, 500) } });
  notifyStaff("cover_request", { name: req.user.username }, { screen: "admin" });
  res.status(201).json(row);
}));

// ------------------------------------------------------------------ admin side
router.use("/admin/cover-requests", auth, staff);
router.use("/admin/media-permissions", auth, staff);

router.get("/admin/cover-requests", asyncHandler(async (req, res) => {
  const status = ["PENDING", "APPROVED", "REJECTED"].includes(req.query.status) ? req.query.status : "PENDING";
  const rows = await prisma.coverRequest.findMany({ where: { status }, orderBy: { createdAt: "desc" }, take: clampInt(req.query.limit, 50, 200) });
  const users = await prisma.user.findMany({ where: { id: { in: rows.map((r) => r.userId) } }, select: USER_SELECT });
  const shaped = new Map((await toUsers(users, true)).map((u) => [u.id, u]));
  res.json(rows.map((r) => ({ ...r, user: shaped.get(r.userId) || null })));
}));

function grantData(body, kind) {
  let allowGif = body.allowGif !== undefined ? bool(body.allowGif) : kind !== "VIDEO";
  let allowVideo = body.allowVideo !== undefined ? bool(body.allowVideo) : kind !== "GIF";
  let expiresAt = null;
  if (body.durationDays !== undefined && body.durationDays !== null && body.durationDays !== "") {
    const d = Number(body.durationDays);
    if (!Number.isFinite(d) || d < 1 || d > 3650) throw httpError(400, "INVALID_DURATION", "Invalid duration");
    expiresAt = new Date(Date.now() + d * 86400000);
  }
  return { allowGif, allowVideo, expiresAt };
}

router.patch("/admin/cover-requests/:id", adminOnly, asyncHandler(async (req, res) => {
  const status = String(req.body.status || "");
  if (!["APPROVED", "REJECTED"].includes(status)) throw httpError(400, "INVALID_STATUS", "Invalid status");
  const row = await prisma.coverRequest.findUnique({ where: { id: req.params.id } });
  if (!row) throw httpError(404, "NOT_FOUND", "Request not found");
  if (row.status !== "PENDING") throw httpError(409, "ALREADY_DECIDED", "Request already decided");
  const note = optStr(req.body.note, 500);
  if (status === "APPROVED") {
    const g = grantData(req.body, row.kind);
    await prisma.mediaPermission.upsert({
      where: { userId: row.userId },
      create: { userId: row.userId, ...g, grantedById: req.user.id, note },
      update: { ...g, grantedById: req.user.id, note }
    });
  }
  const updated = await prisma.coverRequest.update({ where: { id: row.id }, data: { status, note, decidedById: req.user.id, decidedAt: new Date() } });
  invalidate(row.userId);
  notify(row.userId, "cover_decision", { approved: status === "APPROVED", note }, { data: { screen: "profile" } });
  await audit(req.user, "COVER_REQUEST_" + status, "USER", row.userId, note || row.kind);
  res.json(updated);
}));

router.get("/admin/media-permissions", asyncHandler(async (req, res) => {
  const rows = await prisma.mediaPermission.findMany({ orderBy: { updatedAt: "desc" }, take: 200 });
  const users = await prisma.user.findMany({ where: { id: { in: rows.map((r) => r.userId) } }, select: USER_SELECT });
  const shaped = new Map((await toUsers(users, true)).map((u) => [u.id, u]));
  const now = Date.now();
  res.json(rows.map((r) => ({ ...r, active: !r.expiresAt || r.expiresAt.getTime() > now, user: shaped.get(r.userId) || null })));
}));

// Manual grant (super admin only). durationDays omitted/null = no expiry.
router.put("/admin/media-permissions/:userId", adminOnly, asyncHandler(async (req, res) => {
  const target = await prisma.user.findUnique({ where: { id: req.params.userId }, select: { id: true } });
  if (!target) throw httpError(404, "NOT_FOUND", "User not found");
  const g = grantData(req.body, "BOTH");
  if (!g.allowGif && !g.allowVideo) throw httpError(400, "NOTHING_ALLOWED", "Allow at least one media type or revoke the permission");
  const note = optStr(req.body.note, 500);
  const row = await prisma.mediaPermission.upsert({
    where: { userId: target.id },
    create: { userId: target.id, ...g, grantedById: req.user.id, note },
    update: { ...g, grantedById: req.user.id, note }
  });
  invalidate(target.id);
  await audit(req.user, "MEDIA_PERMISSION_GRANT", "USER", target.id, `gif=${g.allowGif} video=${g.allowVideo} until=${g.expiresAt ? g.expiresAt.toISOString() : "never"}`);
  res.json(row);
}));

router.delete("/admin/media-permissions/:userId", adminOnly, asyncHandler(async (req, res) => {
  await prisma.mediaPermission.deleteMany({ where: { userId: req.params.userId } });
  invalidate(req.params.userId);
  await audit(req.user, "MEDIA_PERMISSION_REVOKE", "USER", req.params.userId, optStr(req.body && req.body.note, 500));
  res.json({ ok: true });
}));

module.exports = router;
