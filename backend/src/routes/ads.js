const express = require("express");
const prisma = require("../lib/prisma");
const upload = require("../lib/upload");
const { auth, staff, adminOnly } = require("../lib/auth");
const { storeUpload } = require("../lib/storage");
const { audit } = require("../lib/audit");
const { asyncHandler, httpError, clampInt, str, optStr, bool, parseDate, rateLimit } = require("../lib/util");

const router = express.Router();
const PLACEMENTS = ["FEED", "NEWS", "BANNER"];
const counterLimiter = rateLimit({ windowMs: 60 * 1000, max: 120, key: (req) => (req.user ? req.user.id : req.ip) });

const publicShape = (a) => ({ id: a.id, title: a.title, body: a.body, imageUrl: a.imageUrl, linkUrl: a.linkUrl, advertiser: a.advertiser, placement: a.placement });

// Ads currently running for a placement (optionally targeted to a wilaya). Always labelled "sponsored" by the app.
router.get("/ads", auth, asyncHandler(async (req, res) => {
  const placement = PLACEMENTS.includes(String(req.query.placement)) ? String(req.query.placement) : "FEED";
  const now = new Date();
  const wilaya = optStr(req.query.wilaya, 60);
  const rows = await prisma.ad.findMany({
    where: {
      active: true, placement,
      AND: [
        { OR: [{ startsAt: null }, { startsAt: { lte: now } }] },
        { OR: [{ endsAt: null }, { endsAt: { gt: now } }] },
        { OR: [{ wilaya: null }, ...(wilaya ? [{ wilaya }] : [])] }
      ]
    },
    orderBy: { createdAt: "desc" }, take: clampInt(req.query.limit, 5, 20)
  });
  res.json(rows.map(publicShape));
}));

router.post("/ads/:id/impression", auth, counterLimiter, asyncHandler(async (req, res) => {
  await prisma.ad.updateMany({ where: { id: req.params.id }, data: { impressions: { increment: 1 } } });
  res.json({ ok: true });
}));

router.post("/ads/:id/click", auth, counterLimiter, asyncHandler(async (req, res) => {
  await prisma.ad.updateMany({ where: { id: req.params.id }, data: { clicks: { increment: 1 } } });
  res.json({ ok: true });
}));

// ---------------------------------------------------------------- admin
function readAd(body, partial) {
  const data = {};
  if (!partial || body.title !== undefined) {
    const t = str(body.title, 120);
    if (!t) throw httpError(400, "MISSING_FIELDS", "Title is required");
    data.title = t;
  }
  if (body.body !== undefined) data.body = optStr(body.body, 500);
  if (body.advertiser !== undefined) data.advertiser = optStr(body.advertiser, 120);
  if (body.linkUrl !== undefined) {
    const u = optStr(body.linkUrl, 500);
    if (u && !/^https?:\/\//i.test(u)) throw httpError(400, "INVALID_URL", "Link must start with http(s)://");
    data.linkUrl = u;
  }
  if (body.placement !== undefined) {
    const p = String(body.placement).toUpperCase();
    if (!PLACEMENTS.includes(p)) throw httpError(400, "INVALID_PLACEMENT", "Invalid placement");
    data.placement = p;
  }
  if (body.wilaya !== undefined) data.wilaya = optStr(body.wilaya, 60);
  if (body.active !== undefined) data.active = bool(body.active);
  if (body.startsAt !== undefined) data.startsAt = parseDate(body.startsAt);
  if (body.endsAt !== undefined) data.endsAt = parseDate(body.endsAt);
  if (bool(body.removeImage)) data.imageUrl = null;
  if (data.startsAt && data.endsAt && data.endsAt <= data.startsAt) throw httpError(400, "INVALID_DATES", "End date must be after start date");
  return data;
}

router.get("/admin/ads", auth, staff, asyncHandler(async (req, res) => {
  res.json(await prisma.ad.findMany({ orderBy: { createdAt: "desc" }, take: clampInt(req.query.limit, 100, 200) }));
}));

router.post("/admin/ads", auth, adminOnly, upload.single("image"), asyncHandler(async (req, res) => {
  const data = readAd(req.body, false);
  if (req.file) data.imageUrl = (await storeUpload(req.file, { kinds: ["image"], ownerId: req.user.id, maxBytes: 8 * 1024 * 1024 })).url;
  const ad = await prisma.ad.create({ data: { ...data, createdById: req.user.id } });
  await audit(req.user, "AD_CREATE", "AD", ad.id, ad.title);
  res.status(201).json(ad);
}));

router.patch("/admin/ads/:id", auth, adminOnly, upload.single("image"), asyncHandler(async (req, res) => {
  const data = readAd(req.body, true);
  if (req.file) data.imageUrl = (await storeUpload(req.file, { kinds: ["image"], ownerId: req.user.id, maxBytes: 8 * 1024 * 1024 })).url;
  const ad = await prisma.ad.update({ where: { id: req.params.id }, data });
  await audit(req.user, "AD_UPDATE", "AD", ad.id, Object.keys(data).join(","));
  res.json(ad);
}));

router.delete("/admin/ads/:id", auth, adminOnly, asyncHandler(async (req, res) => {
  await prisma.ad.delete({ where: { id: req.params.id } });
  await audit(req.user, "AD_DELETE", "AD", req.params.id);
  res.json({ ok: true });
}));

module.exports = router;
