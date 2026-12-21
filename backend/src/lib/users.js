const prisma = require("./prisma");

// Never select passwordHash/email for public output.
const USER_SELECT = {
  id: true, username: true, displayName: true, bio: true, avatarUrl: true,
  phone: true, whatsapp: true, role: true, isVerified: true, createdAt: true,
  coverUrl: true, coverType: true, coverPosY: true
};

async function profileMap(ids) {
  const unique = [...new Set(ids.filter(Boolean))];
  if (!unique.length) return new Map();
  let rows = [];
  try {
    rows = await prisma.sawtAljazairProfile.findMany({ where: { userId: { in: unique } } });
  } catch (e) {
    console.error("profileMap failed", e.message);
  }
  return new Map(rows.map((r) => [r.userId, r]));
}

// opts.self: the viewer is the account owner (or an internal caller) so private fields stay visible.
function shape(u, p, admin = false, opts = {}) {
  if (!u) return null;
  const seeAll = !!(admin || opts.self);
  const hidePhone = !seeAll && p && p.showPhone === false;
  const hideWilaya = !seeAll && p && p.showWilaya === false;
  const cover = opts.coverAllowed === false ? null : u.coverUrl || null;
  const out = {
    id: u.id,
    username: u.username,
    name: (p && p.displayName) || u.displayName || u.username,
    bio: u.bio || null,
    avatarUrl: u.avatarUrl || null,
    phone: hidePhone ? null : u.phone || null,
    whatsapp: hidePhone ? null : u.whatsapp || null,
    wilaya: hideWilaya ? null : (p && p.wilaya) || null,
    coverUrl: cover,
    coverType: cover ? u.coverType || "IMAGE" : null,
    coverPosY: typeof u.coverPosY === "number" ? u.coverPosY : 0.5,
    privacy: {
      showPhone: !(p && p.showPhone === false),
      showWilaya: !(p && p.showWilaya === false),
      showBioInSearch: !(p && p.showBioInSearch === false),
      messagePrivacy: (p && p.messagePrivacy) || "EVERYONE"
    },
    role: u.role,
    isVerified: !!u.isVerified,
    createdAt: u.createdAt
  };
  if (admin) {
    out.email = u.email || null;
    out.banned = !!(p && p.banned);
    out.bannedReason = (p && p.bannedReason) || null;
    out.lastSeenAt = (p && p.lastSeenAt) || null;
    out.language = (p && p.language) || null;
  }
  return out;
}

// Animated covers (GIF/video) are only shown while the owner still holds a valid permission.
async function allowedAnimated(users) {
  const need = users.filter((u) => u && u.coverUrl && ["GIF", "VIDEO"].includes(u.coverType) && u.role !== "ADMIN");
  if (!need.length) return new Map();
  let rows = [];
  try {
    rows = await prisma.mediaPermission.findMany({ where: { userId: { in: need.map((u) => u.id) } } });
  } catch (e) { console.error("permission lookup failed", e.message); }
  const now = Date.now();
  const byUser = new Map(rows.map((r) => [r.userId, r]));
  const out = new Map();
  for (const u of need) {
    const r = byUser.get(u.id);
    const valid = r && (!r.expiresAt || r.expiresAt.getTime() > now);
    out.set(u.id, !!(valid && (u.coverType === "GIF" ? r.allowGif : r.allowVideo)));
  }
  return out;
}

async function toUsers(users, admin = false, opts = {}) {
  const [map, anim] = await Promise.all([profileMap(users.map((u) => u && u.id)), allowedAnimated(users)]);
  return users.map((u) => shape(u, u ? map.get(u.id) : null, admin, { ...opts, coverAllowed: u && anim.has(u.id) ? anim.get(u.id) : true }));
}

async function toUser(u, admin = false, opts = {}) {
  if (!u) return null;
  return (await toUsers([u], admin, opts))[0];
}

async function languageOf(userId) {
  try {
    const p = await prisma.sawtAljazairProfile.findUnique({ where: { userId }, select: { language: true } });
    return (p && p.language) || "ar";
  } catch { return "ar"; }
}

module.exports = { USER_SELECT, profileMap, shape, toUsers, toUser, languageOf };
