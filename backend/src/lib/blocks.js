const prisma = require("./prisma");

/** Ids of users hidden from `userId`: those they blocked and those who blocked them. */
async function hiddenUserIds(userId) {
  if (!userId) return [];
  try {
    const rows = await prisma.userBlock.findMany({
      where: { OR: [{ blockerId: userId }, { blockedId: userId }] },
      select: { blockerId: true, blockedId: true }
    });
    return [...new Set(rows.map((r) => (r.blockerId === userId ? r.blockedId : r.blockerId)))];
  } catch (e) {
    console.error("block lookup failed", e.message);
    return [];
  }
}

async function blockBetween(a, b) {
  if (!a || !b || a === b) return { byMe: false, byOther: false };
  const rows = await prisma.userBlock.findMany({
    where: { OR: [{ blockerId: a, blockedId: b }, { blockerId: b, blockedId: a }] },
    select: { blockerId: true }
  });
  return { byMe: rows.some((r) => r.blockerId === a), byOther: rows.some((r) => r.blockerId === b) };
}

module.exports = { hiddenUserIds, blockBetween };
