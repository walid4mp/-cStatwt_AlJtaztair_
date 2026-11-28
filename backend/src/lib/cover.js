const prisma = require("./prisma");
const { sniff } = require("./storage");
const { httpError } = require("./util");

const MB = 1024 * 1024;
const LIMITS = {
  avatar: 5 * MB,
  coverImage: 8 * MB,   // still images and GIFs
  coverVideo: 15 * MB   // short looping video (muted autoplay on the client)
};

// Real type from the file's bytes: IMAGE | GIF | VIDEO.
function coverKindOf(file) {
  const info = file && file.buffer ? sniff(file.buffer) : null;
  if (!info) throw httpError(415, "UNSUPPORTED_FILE", "Unsupported file type");
  if (info.mime === "image/gif") return "GIF";
  if (info.kind === "video") return "VIDEO";
  if (info.kind === "image") return "IMAGE";
  throw httpError(415, "UNSUPPORTED_FILE", "Unsupported file type");
}

// ADMIN always may; everyone else (including moderators) needs an unexpired grant.
async function coverPermission(user) {
  if (user.role === "ADMIN") return { allowGif: true, allowVideo: true, expiresAt: null, source: "admin" };
  const r = await prisma.mediaPermission.findUnique({ where: { userId: user.id } });
  if (!r || (r.expiresAt && r.expiresAt.getTime() <= Date.now())) return { allowGif: false, allowVideo: false, expiresAt: null, source: "none" };
  return { allowGif: r.allowGif, allowVideo: r.allowVideo, expiresAt: r.expiresAt, source: "grant" };
}

module.exports = { LIMITS, coverKindOf, coverPermission };
