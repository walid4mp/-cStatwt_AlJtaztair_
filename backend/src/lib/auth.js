const jwt = require("jsonwebtoken");
const prisma = require("./prisma");
const { JWT_SECRET } = require("./config");

// `tv` (token version) lets the server revoke every older token of an account
// (password change/reset). Tokens issued before v2.2 carry no `tv` and count as version 0.
function sign(user, tokenVersion = 0) {
  return jwt.sign({ id: user.id, role: user.role, username: user.username, tv: tokenVersion }, JWT_SECRET, { expiresIn: "30d" });
}

async function tokenVersionOf(userId) {
  try {
    const p = await prisma.sawtAljazairProfile.findUnique({ where: { userId }, select: { tokenVersion: true } });
    return (p && p.tokenVersion) || 0;
  } catch { return 0; }
}

/** Invalidate every existing token of the user and return the new version. */
async function bumpTokenVersion(userId) {
  const p = await prisma.sawtAljazairProfile.upsert({
    where: { userId }, create: { userId, tokenVersion: 1 }, update: { tokenVersion: { increment: 1 } }, select: { tokenVersion: true }
  });
  invalidate(userId);
  return p.tokenVersion;
}

const cache = new Map(); // id -> { at, value }
const TTL = 20000;

function invalidate(id) { cache.delete(id); }

async function loadAuthUser(id) {
  const hit = cache.get(id);
  if (hit && Date.now() - hit.at < TTL) return hit.value;
  const user = await prisma.user.findUnique({ where: { id }, select: { id: true, role: true, username: true, isVerified: true } });
  let value = null;
  if (user) {
    let banned = false, bannedReason = null, tokenVersion = 0;
    try {
      const p = await prisma.sawtAljazairProfile.findUnique({ where: { userId: id }, select: { banned: true, bannedReason: true, tokenVersion: true } });
      banned = !!(p && p.banned);
      bannedReason = (p && p.bannedReason) || null;
      tokenVersion = (p && p.tokenVersion) || 0;
    } catch { /* profile table optional */ }
    value = { ...user, banned, bannedReason, tokenVersion };
  }
  cache.set(id, { at: Date.now(), value });
  return value;
}

function tokenFrom(req) {
  const raw = req.headers.authorization || "";
  return raw.startsWith("Bearer ") ? raw.slice(7) : null;
}

async function auth(req, res, next) {
  try {
    const token = tokenFrom(req);
    if (!token) return res.status(401).json({ code: "UNAUTHORIZED", error: "Unauthorized" });
    let payload;
    try { payload = jwt.verify(token, JWT_SECRET); }
    catch { return res.status(401).json({ code: "INVALID_TOKEN", error: "Invalid token" }); }
    const u = await loadAuthUser(payload.id);
    if (!u) return res.status(401).json({ code: "INVALID_TOKEN", error: "Account not found" });
    if ((payload.tv || 0) !== (u.tokenVersion || 0)) return res.status(401).json({ code: "SESSION_REVOKED", error: "Session expired. Please sign in again." });
    if (u.banned) return res.status(403).json({ code: "BANNED", error: u.bannedReason || "Account restricted" });
    req.user = { id: u.id, role: u.role, username: u.username, isVerified: u.isVerified };
    next();
  } catch (e) { next(e); }
}

function isStaff(user) { return !!user && ["ADMIN", "MODERATOR"].includes(user.role); }

function staff(req, res, next) {
  if (!isStaff(req.user)) return res.status(403).json({ code: "FORBIDDEN", error: "Admin only" });
  next();
}

function adminOnly(req, res, next) {
  if (!req.user || req.user.role !== "ADMIN") return res.status(403).json({ code: "FORBIDDEN", error: "Administrator only" });
  next();
}

function verifySocketToken(token) {
  return jwt.verify(token, JWT_SECRET);
}

/** Optional auth: sets req.user when a valid token is sent, never rejects. */
async function optionalAuth(req, _res, next) {
  try {
    const token = tokenFrom(req);
    if (token) {
      const payload = jwt.verify(token, JWT_SECRET);
      const u = await loadAuthUser(payload.id);
      if (u && !u.banned && (payload.tv || 0) === (u.tokenVersion || 0)) req.user = { id: u.id, role: u.role, username: u.username, isVerified: u.isVerified };
    }
  } catch { /* anonymous */ }
  next();
}

module.exports = { sign, tokenVersionOf, bumpTokenVersion, optionalAuth, auth, staff, adminOnly, isStaff, invalidate, loadAuthUser, verifySocketToken };
