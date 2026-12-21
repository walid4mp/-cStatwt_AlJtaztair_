// Public, read-only preview pages for shared links (/p/:id posts, /n/:id news).
// Only public content is exposed: hidden posts and unpublished news return 404.
const express = require("express");
const prisma = require("../lib/prisma");
const cfg = require("../lib/config");
const { asyncHandler } = require("../lib/util");

const router = express.Router();

const esc = (v) => String(v == null ? "" : v).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const abs = (req, u) => (!u ? "" : /^https?:\/\//.test(u) ? u : `${cfg.publicBaseUrl || `${req.protocol}://${req.get("host")}`}${u}`);

function page(req, { title, text, image, meta }) {
  const t = esc(title).slice(0, 200);
  const d = esc(text).slice(0, 300);
  return `<!DOCTYPE html><html lang="ar" dir="auto"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>${t} — صوت الجزائر</title><meta property="og:title" content="${t}"><meta property="og:description" content="${d}">
${image ? `<meta property="og:image" content="${esc(abs(req, image))}">` : ""}<meta name="robots" content="noindex">
<style>body{margin:0;font-family:system-ui,-apple-system,"Segoe UI",Tahoma,sans-serif;background:#f3f6f4;color:#10251a}
main{max-width:640px;margin:0 auto;padding:24px 16px}.card{background:#fff;border-radius:20px;padding:20px;box-shadow:0 8px 30px rgba(6,78,42,.08)}
h1{font-size:22px;margin:0 0 8px}p{line-height:1.7;white-space:pre-wrap}img{width:100%;border-radius:14px;margin-top:12px}
.meta{color:#5b6b62;font-size:13px}.brand{font-weight:900;color:#087f3e;margin-bottom:14px}</style></head>
<body><main><div class="brand">صوت الجزائر · Sawt Aljazair</div><div class="card"><h1 dir="auto">${t}</h1>
<div class="meta">${esc(meta)}</div><p dir="auto">${esc(text)}</p>${image ? `<img src="${esc(abs(req, image))}" alt="">` : ""}</div></main></body></html>`;
}

function send(res, html) {
  res.set({ "Content-Type": "text/html; charset=utf-8", "Content-Security-Policy": "default-src 'none'; img-src * data:; style-src 'unsafe-inline'", "Cache-Control": "public, max-age=300" });
  res.send(html);
}

router.get("/p/:id", asyncHandler(async (req, res) => {
  const p = await prisma.post.findUnique({ where: { id: req.params.id }, include: { author: { select: { displayName: true, username: true } } } });
  if (!p || p.hidden) return res.status(404).send("Not found");
  send(res, page(req, {
    title: p.title || (p.author ? p.author.displayName : "Post"),
    text: p.body || "",
    image: p.mediaType === "IMAGE" ? p.mediaUrl : null,
    meta: `${p.author ? "@" + p.author.username + " · " : ""}${p.createdAt.toISOString().slice(0, 10)}`
  }));
}));

router.get("/n/:id", asyncHandler(async (req, res) => {
  const n = await prisma.newsArticle.findUnique({ where: { id: req.params.id } });
  if (!n || !n.published || n.publishedAt > new Date()) return res.status(404).send("Not found");
  send(res, page(req, {
    title: n.title, text: n.summary || n.body, image: n.imageUrl,
    meta: `${n.sourceName} · ${n.publishedAt.toISOString().slice(0, 10)}`
  }));
}));

module.exports = router;
