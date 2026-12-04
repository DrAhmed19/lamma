// سيرفر غرف لمّة — السيرفر هو اللي يدير اللعبة ويحسم النتيجة.
//
// GET  /new              → { code }  يسوّي غرفة جديدة بكود من 4 حروف
// GET  /quick?game=ID    → { code }  لعب سريع ويا ناس ثانين: يلگي غرفة عامة تنتظر، أو يسوّي وحدة
// GET  /waiting          → { games: {ID: عدد} }  كم واحد ينتظر بكل لعبة (للرئيسية «العب الآن»؛ بس أعداد)
// GET  /info/<CODE>      → { exists, players, game, host }  (رابط الدعوة /j/CODE يقراه)
// GET  /ws/<CODE>        → WebSocket للغرفة
//
// قواعد الألعاب مكتوبة بـ Dart (lib/logic/) ومبنية لـ JavaScript بـ logic.js،
// فالسيرفر والتطبيق يشغّلون نفس القواعد بالضبط.
// نسخة Dart من هذا الملف بـ lib/net/lan_room.dart (للعب على نفس الشبكة). أي تغيير هنا ينعمل هناك.
//
// - كل لاعب ياخذ مقعد (0..3) ويتذكره بالـ token، فإذا انقطع ورجع يرجع لنفس مكانه.
// - إذا طلع أي واحد (حتى صاحب الغرفة) اللعبة تكمل للباقين.
//   بلعبة لاعبين: إذا طلع أو غاب 45 ثانية، الثاني يفوز وبعدها الكل يرجع للغرفة.
// - صاحب الغرفة يختار اللعبة ويبدي، ويگدر يطرد أو يسلّم الغرفة. إذا انقطع يبقى صاحبها 20 ثانية.
// - "مرة ثانية" يزيد رقم الجولة حتى اللي رجع للغرفة تنفتح عنده اللعبة.
// - بطولة: صاحب الغرفة يختار كم لعبة، والفائز بكل وحدة ياخذ 3 نقاط (التعادل نقطة للكل).
// - الغرف العامة (لعب سريع): ماكو صاحب غرفة يتحكم، واللعب يبدي تلقائياً.
//
// رسائل العميل: join, cfg, cap, report, start, tour, in, again, lobby, quit, leave, kick, host, emo, ping
// رسائل السيرفر: you, room, state, notice, emo, err, pong

import "./logic.js";

const ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ"; // بدون I و O حتى ما تلتبس
const MAX_PLAYERS = 8; // العائلة 8. صاحب الغرفة يگدر يقلل العدد (cap)
const IDLE_MS = 2 * 60 * 60 * 1000; // الغرفة تنمسح بعد ساعتين بدون نشاط
const FORFEIT_DEFAULT = 45 * 1000; // بمباراة: اللي غاب 45 ثانية = انسحب
const HOST_GRACE_DEFAULT = 20 * 1000; // صاحب الغرفة يبقى صاحبها 20 ثانية إذا انقطع
const LOBBY_DROP_DEFAULT = 3 * 60 * 1000; // بالغرفة: اللي انقطع 3 دقايق ينشال
const PUBLIC_DROP_MS = 30 * 1000; // بالغرف العامة أسرع
const END_DELAY_DEFAULT = 4000; // بعد ما تخلص المباراة لأن طلع لاعب
const FAMILY_NEXT_MS = 12000; // بطولة العائلة: المباراة الجاية تبدي وحدها بعد النتيجة
const AUTO_START_MS = 12 * 1000; // الغرف العامة: تبدي بعد 12 ثانية من وصول لاعبين
const BOT_FILL_MS = 20 * 1000; // الغرف العامة: إذا واحد بس انتظر 20 ثانية، يكمّل وياه الكمبيوتر (مكتوب عليه «الكمبيوتر»)
const FULL_START_MS = 5 * 1000; // الغرف العامة: إذا اكتملت، عدّ تنازلي 5 ثواني (يشوفون الخصم ويگدرون يطلعون)
// حفظ حالة الألعاب السريعة (بس للرجوع إذا السيرفر نام). كل كتابة تنحسب من حد Cloudflare
// المجاني (100 ألف صف باليوم)، فكل 10 ثواني وبس إذا تغيّرت
const SAVE_EVERY_MS = 10000;
const EMOJIS = 12; // عدد التفاعلات (القائمة بالتطبيق)

/// أكثر عدد لاعبين لكل لعبة
const GAME_MAX = { xo: 2, connect4: 2, tug: 2, hockey: 2, pigeon: 4, reaction: 4, quiz: 4, muhaibes: 8, domino: 4, whois: 8, spy: 8, hazura: 8, draw: 8, soccer: 4, memory: 4, math: 8, ship: 4 };
/// أقل عدد لاعبين (الباقي 2)
const GAME_MIN = { muhaibes: 4, whois: 3, spy: 3, hazura: 4, draw: 3 };
/// ألعاب ما تنلعب ويا الغرباء (اللعب السريع)
const NO_QUICK = new Set(["muhaibes", "whois", "spy", "hazura", "draw", "ship"]);
/// ألعاب تنلعب بأعداد معينة بس (الدومينو: 2 أو 4)
const GAME_COUNTS = { domino: [2, 4], soccer: [2, 4] };
/// أكثر عدد باللعب السريع ويا الغرباء (الدومينو: لاعبين بس)
const QUICK_MAX = { domino: 2, soccer: 2 };
const quickMax = (g) => QUICK_MAX[g] ?? GAME_MAX[g];
const gameFits = (g, n) =>
  (GAME_MAX[g] ?? 0) >= n && (GAME_MIN[g] ?? 2) <= n && (!GAME_COUNTS[g] || GAME_COUNTS[g].includes(n));

/// الأشكال المختارة: {لعبة: رقم 1-3} بس (الواجهة تتحقق منها، وهنا نحدّها حتى ما تكبر الرسالة)
const cleanSkins = (x) => {
  const out = {};
  if (!x || typeof x !== "object" || Array.isArray(x)) return out;
  for (const [k, v] of Object.entries(x).slice(0, 12)) {
    if (/^[a-z0-9]{1,12}$/.test(k) && Number.isInteger(v) && v >= 1 && v <= 3) out[k] = v;
  }
  return out;
};

/// بطولة العائلة: كل واحد يلعب ويا اللي جنبه بالدائرة (n مباراة، كل لاعب مباراتين ضد خصمين مختلفين).
/// الزوجية أول ثم الفردية حتى نفس اللاعب ما يلعب مباراتين ورا بعض قدر الإمكان. (نفسها بـ lan_room.dart)
const familyPairs = (seats) => {
  const n = seats.length;
  const pairs = [];
  for (const start of [0, 1]) for (let i = start; i < n; i += 2) pairs.push([seats[i], seats[(i + 1) % n]]);
  return pairs;
};

/// أسباب الإبلاغ
const REPORT_REASONS = { name: "اسم غير مناسب", abuse: "سلوك مسيء", cheat: "غش", other: "أسباب أخرى" };
const DAY_MS = 24 * 60 * 60 * 1000;
/// المنع التلقائي: المخالفة الأولى تنبيه، الثانية يوم، الثالثة 3 أيام، وبعدها أسبوع
const BAN_STEPS = [0, DAY_MS, 3 * DAY_MS, 7 * DAY_MS];
const WARN_TEXT = "وصلتنا شكاوى عن سلوكك، التكرار يعرضك للمنع.";

/// رقم عام للجهاز: من رقمه السري (token) بتشفير باتجاه واحد، حتى ينعرض للناس بدون ما يكشف السري
async function pidOf(token) {
  if (!token) return "";
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode("lamma:" + token));
  return [...new Uint8Array(d)].slice(0, 8).map((b) => b.toString(16).padStart(2, "0")).join("");
}

// حد لإنشاء الغرف والبحث السريع لكل عنوان IP (بذاكرة الـWorker، يكفي لإيقاف التخريب البسيط).
// ما ينطبق محلياً (بدون IP). 6 غرف بالدقيقة و30 بحث سريع بالدقيقة.
const hits = new Map();
function limited(req, kind, max) {
  const ip = req.headers.get("cf-connecting-ip");
  if (!ip) return false;
  const now = Date.now();
  const k = kind + ip;
  const a = (hits.get(k) ?? []).filter((t) => now - t < 60000);
  a.push(now);
  hits.set(k, a);
  if (hits.size > 5000) for (const [kk, v] of hits) if (now - v[v.length - 1] > 60000) hits.delete(kk);
  return a.length > max;
}

// مقارنة بزمن ثابت (حتى ما يتخمّن المفتاح من وقت الرد)
function sameKey(a, b) {
  a = String(a);
  b = String(b);
  let d = a.length ^ b.length;
  for (let i = 0; i < Math.max(a.length, b.length); i++) d |= (a.charCodeAt(i) || 0) ^ (b.charCodeAt(i) || 0);
  return d === 0;
}

const cleanPids = (a) => (Array.isArray(a) ? a.filter((x) => typeof x === "string" && /^[0-9a-f]{16}$/.test(x)).slice(0, 100) : []);

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "*",
};

function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "content-type": "application/json", ...cors },
  });
}

function randomCode() {
  const b = new Uint8Array(4);
  crypto.getRandomValues(b);
  return [...b].map((x) => ALPHABET[x % ALPHABET.length]).join("");
}

export default {
  // أي خطأ (مثلاً حد Cloudflare اليومي للـDurable Objects) يرجع رسالته بدل صفحة 1101 الفاضية،
  // حتى نعرف السبب من التطبيق أو من المتصفح
  async fetch(req, env) {
    try {
      return await handle(req, env);
    } catch (e) {
      return json({ error: "server", detail: String(e?.message ?? e).slice(0, 300) }, 500);
    }
  },
};

async function handle(req, env) {
  {
    const url = new URL(req.url);
    if (req.method === "OPTIONS") return new Response(null, { headers: cors });

    if (url.pathname === "/new") {
      if (limited(req, "new", 6)) return json({ error: "slow" }, 429);
      for (let i = 0; i < 8; i++) {
        const code = randomCode();
        const stub = env.ROOMS.get(env.ROOMS.idFromName(code));
        const r = await stub.fetch(`https://room/init?code=${code}`);
        if (r.ok) return json({ code });
      }
      return json({ error: "busy" }, 503);
    }

    if (url.pathname === "/quick") {
      if (limited(req, "quick", 30)) return json({ error: "slow" }, 429);
      // POST {game, dev, avoid}: dev = رقم الجهاز (حتى نتأكد من المنع)، avoid = اللي حاظرهم
      let body = {};
      if (req.method === "POST") {
        try {
          body = await req.json();
        } catch (_) {}
      }
      const game = String(body.game ?? url.searchParams.get("game") ?? "");
      if (!GAME_MAX[game] || NO_QUICK.has(game)) return json({ error: "game" }, 400);
      const pid = await pidOf(String(body.dev ?? "").slice(0, 40));
      let warn = null;
      if (pid && env.MOD) {
        const c = await (await env.MOD.get(env.MOD.idFromName("mod")).fetch(`https://mod/check?pid=${pid}`)).json();
        if (c.banned) return json({ error: "banned", ...c.banned });
        warn = c.warn;
      }
      const mm = env.MATCH.get(env.MATCH.idFromName("mm"));
      const r = await mm.fetch("https://mm/find", {
        method: "POST",
        body: JSON.stringify({ game, pid, avoid: cleanPids(body.avoid) }),
      });
      const out = await r.json();
      if (warn && out.code) out.warn = warn;
      return json(out, r.status);
    }

    if (url.pathname === "/waiting") {
      const mm = env.MATCH.get(env.MATCH.idFromName("mm"));
      return json(await (await mm.fetch("https://mm/waiting")).json());
    }

    // صفحة الإدارة (برابط سري): الإبلاغات والممنوعين
    if (url.pathname === "/admin" || url.pathname === "/admin/act") {
      const key = env.ADMIN_KEY;
      let form = null;
      if (req.method === "POST") form = Object.fromEntries(new URLSearchParams(await req.text()));
      const given = form?.key ?? url.searchParams.get("key") ?? "";
      if (!key || !sameKey(given, key) || !env.MOD) return new Response("not found", { status: 404 });
      const mod = env.MOD.get(env.MOD.idFromName("mod"));
      if (form && url.pathname === "/admin/act") {
        await mod.fetch("https://mod/admin/act", { method: "POST", body: JSON.stringify({ pid: form.pid, act: form.act }) });
      }
      const data = await (await mod.fetch("https://mod/admin")).json();
      return new Response(adminPage(data, key), { headers: { "content-type": "text/html; charset=utf-8", "cache-control": "no-store", "referrer-policy": "no-referrer", "x-robots-tag": "noindex, nofollow", "x-content-type-options": "nosniff", "content-security-policy": "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'" } });
    }

    // هل أكو غرفة بهالكود؟ (حتى التطبيق يعرف يدوّر بالشبكة المحلية إذا ماكو)
    const info = url.pathname.match(/^\/info\/([A-Za-z]{4})$/);
    if (info) {
      const stub = env.ROOMS.get(env.ROOMS.idFromName(info[1].toUpperCase()));
      const r = await stub.fetch("https://room/info");
      return json(await r.json());
    }

    const m = url.pathname.match(/^\/ws\/([A-Za-z]{4})$/);
    if (m) {
      if (req.headers.get("Upgrade") !== "websocket") return json({ error: "need websocket" }, 426);
      const code = m[1].toUpperCase();
      const stub = env.ROOMS.get(env.ROOMS.idFromName(code));
      return stub.fetch(req);
    }

    return json({ ok: true, name: "lamma-rooms" });
  }
}

// ================================================================ اللعب السريع

/// قائمة الغرف العامة اللي تنتظر لاعبين (وحدة لكل السيرفر)
export class Match {
  constructor(ctx, env) {
    this.ctx = ctx;
    this.env = env;
  }

  async fetch(req) {
    const url = new URL(req.url);
    const now = Date.now();
    const list = (await this.ctx.storage.get("open")) ?? {};
    for (const [c, r] of Object.entries(list)) if (now - r.at > 120000) delete list[c];

    if (url.pathname === "/update") {
      const u = await req.json();
      if (u.open) {
        // pids = اللاعبين بالغرفة، avoid = اللي هم حاظرينهم
        list[u.code] = { game: u.game, n: u.n, max: u.max, pids: cleanPids(u.pids), avoid: cleanPids(u.avoid), at: now };
      } else {
        delete list[u.code];
      }
      await this.ctx.storage.put("open", list);
      return new Response("ok");
    }

    if (url.pathname === "/waiting") {
      // بس أعداد لكل لعبة (بدون رموز الغرف أو أي شي عن اللاعبين)
      const games = {};
      for (const r of Object.values(list)) if (r.n < r.max) games[r.game] = (games[r.game] ?? 0) + r.n;
      return json({ games });
    }

    if (url.pathname === "/find") {
      const q = await req.json();
      const game = q.game;
      const pid = q.pid ?? "";
      const avoid = new Set(q.avoid ?? []);
      const max = quickMax(game);
      if (!max) return json({ error: "game" }, 400);
      // الغرفة اللي بيها أكثر ناس أول (حتى تبدي أسرع)
      const cands = Object.entries(list)
        .filter(([, r]) => r.game === game && r.n < r.max)
        // ما نجمعه ويا اللي حاظرهم، ولا ويا اللي حاظرينه
        .filter(([, r]) => !(r.pids ?? []).some((p) => avoid.has(p)) && !(pid && (r.avoid ?? []).includes(pid)))
        .sort((a, b) => b[1].n - a[1].n);
      if (cands.length) {
        const [code, r] = cands[0];
        r.n += 1; // حجز، حتى اللي يجون سوه يتوزعون صح
        r.at = now;
        if (pid) (r.pids ??= []).push(pid);
        for (const a of avoid) (r.avoid ??= []).push(a);
        await this.ctx.storage.put("open", list);
        return json({ code });
      }
      for (let i = 0; i < 8; i++) {
        const code = randomCode();
        const stub = this.env.ROOMS.get(this.env.ROOMS.idFromName(code));
        const r = await stub.fetch(`https://room/init?code=${code}&public=1&game=${game}`);
        if (r.ok) {
          list[code] = { game, n: 1, max, pids: pid ? [pid] : [], avoid: [...avoid], at: now };
          await this.ctx.storage.put("open", list);
          return json({ code });
        }
      }
      return json({ error: "busy" }, 503);
    }
    return new Response("?", { status: 404 });
  }
}

// ================================================================ الغرفة

export class Room {
  constructor(ctx, env) {
    this.ctx = ctx;
    this.env = env;
    this.game = null; // اللعبة الشغالة (من logic.js)
    this.timer = null; // تكّات الألعاب السريعة
    this.lastSave = 0;
    this.savedState = ""; // آخر حالة انحفظت (حتى ما نكتب نفس الشي)
    this.alarmAt = 0; // آخر منبّه انحفظ
    this.overSeen = false;
    // الـping يرد عليه Cloudflare مباشرة بدون ما يصحّي الغرفة (يوفر من حدود الطلبات والوقت)
    try {
      ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair('{"t":"ping"}', '{"t":"pong"}'));
    } catch (_) {}
    this.lastEmo = {};
    // الأوقات تتغير بالمتغيرات للاختبار
    this.forfeitMs = Number(env.FORFEIT_MS ?? FORFEIT_DEFAULT);
    this.hostGraceMs = Number(env.HOST_GRACE_MS ?? HOST_GRACE_DEFAULT);
    this.lobbyDropMs = Number(env.LOBBY_DROP_MS ?? LOBBY_DROP_DEFAULT);
    this.endDelayMs = Number(env.END_DELAY_MS ?? END_DELAY_DEFAULT);
    this.autoStartMs = Number(env.AUTO_START_MS ?? AUTO_START_MS);
    this.fullStartMs = Number(env.FULL_START_MS ?? FULL_START_MS);
    this.botFillMs = Number(env.BOT_FILL_MS ?? BOT_FILL_MS);
  }

  // ------------------------------------------------------------ تخزين

  async meta() {
    const m = (await this.ctx.storage.get("meta")) ?? null;
    if (m) {
      m.gone ??= {};
      m.banned ??= [];
      m.offlineSince ??= {};
      m.out ??= [];
      m.seats ??= [];
      m.tour ??= null;
      m.autoAt ??= 0;
      m.cap ??= MAX_PLAYERS;
      m.level ??= 1;
      this.trackBots(m);
    }
    return m;
  }

  /// مقاعد الكمبيوتر (تنحسب "موجودة" دائماً)
  trackBots(meta) {
    this.botSet = new Set(Object.entries(meta.players ?? {}).filter(([, p]) => p.bot).map(([s]) => Number(s)));
  }

  isBot(meta, seat) {
    return !!meta.players[seat]?.bot;
  }

  async saveMeta(meta, { touch = true } = {}) {
    this.trackBots(meta);
    if (touch) meta.touched = Date.now();
    await this.ctx.storage.put("meta", meta);
    await this.scheduleAlarm(meta);
  }

  dropMs(meta) {
    return meta.public ? PUBLIC_DROP_MS : this.lobbyDropMs;
  }

  /// أقرب شي لازم السيرفر يصحى بيه
  async scheduleAlarm(meta) {
    let at = (meta.touched ?? Date.now()) + IDLE_MS;
    for (const t of Object.values(meta.offlineSince)) at = Math.min(at, t + this.forfeitMs + 300);
    const hg = meta.gone[meta.host];
    if (hg !== undefined) at = Math.min(at, hg + this.hostGraceMs + 300);
    if (!meta.started) for (const t of Object.values(meta.gone)) at = Math.min(at, t + this.dropMs(meta) + 300);
    if (meta.endAt) at = Math.min(at, meta.endAt);
    if (meta.autoAt) at = Math.min(at, meta.autoAt);
    at = Math.max(at, Date.now() + 50);
    // نفس الموعد تقريباً (المنبّه بعده ما رن): ما نعيد الكتابة
    if (this.alarmAt > Date.now() && Math.abs(at - this.alarmAt) < 1000) return;
    this.alarmAt = at;
    await this.ctx.storage.setAlarm(at);
  }

  async ensureGame(meta) {
    if (this.game || !meta.started) return this.game;
    const s = await this.ctx.storage.get("game");
    if (s) this.game = globalThis.lamma.restore(s);
    this.savedState = s ?? "";
    this.matchSeats = meta.seats;
    this.prepBots(meta);
    return this.game;
  }

  /// لاعبين الكمبيوتر بالمباراة (أرقامهم باللعبة) ومستواهم
  prepBots(meta) {
    this.matchBots = (meta.seats ?? []).map((s, i) => (this.isBot(meta, s) ? i : -1)).filter((i) => i >= 0);
    this.botLevel = meta.level ?? 1;
    this.botAt ??= {};
  }

  /// الكمبيوتر: يفكّر شوية (وقت طبيعي) وبعدين يلعب. يرجّع true إذا لعب شي.
  botTick() {
    if (!this.game || !this.matchBots?.length || this.game.over()) return false;
    const now = Date.now();
    let acted = false;
    for (const p of this.matchBots) {
      const mv = this.game.bot(p, this.botLevel);
      if (!mv) {
        delete this.botAt[p];
        continue;
      }
      if (this.botAt[p] === undefined) {
        const j = JSON.parse(mv);
        const a = j.a;
        const wait = typeof j.w === "number" ? j.w : a === "next" ? 400 : a === "draw" ? 450 : (this.botLevel === 2 ? 700 : 1000) + Math.random() * 800;
        this.botAt[p] = now + wait;
        continue;
      }
      if (now >= this.botAt[p]) {
        delete this.botAt[p];
        this.game.input(p, mv);
        acted = true;
      }
    }
    return acted;
  }

  async saveGame() {
    if (!this.game) return;
    this.lastSave = Date.now();
    const s = this.game.state();
    if (s === this.savedState) return;
    this.savedState = s;
    await this.ctx.storage.put("game", s);
  }

  // ------------------------------------------------------------ اتصالات

  async fetch(req) {
    const url = new URL(req.url);

    if (url.pathname === "/init") {
      const old = await this.meta();
      if (old && Date.now() - old.touched < IDLE_MS) return new Response("taken", { status: 409 });
      await this.ctx.storage.deleteAll();
      this.stopLoop();
      this.game = null;
      this.savedState = "";
      const pub = url.searchParams.get("public") === "1";
      await this.saveMeta({
        code: url.searchParams.get("code"),
        host: -1,
        game: pub ? url.searchParams.get("game") : null,
        crazy: false,
        level: 1, // سهل 0، متوسط 1، صعب 2 (الألعاب اللي بيها مستويات)
        public: pub,
        started: false,
        round: 0,
        seats: [],
        out: [], // مقاعد طلعت من المباراة الحالية
        offlineSince: {}, // مشارك بمباراة انقطع: مقعد → وقت
        gone: {}, // أي لاعب انقطع: مقعد → وقت
        banned: [], // tokens مطرودين
        endAt: 0, // رجوع الكل للغرفة بعد ما تخلص المباراة لأن طلع لاعب
        autoAt: 0, // الغرف العامة: وقت البداية التلقائية
        cap: MAX_PLAYERS, // أكثر عدد لاعبين بالغرفة (صاحب الغرفة يحدده)
        tour: null, // البطولة
        players: {}, // مقعد → { name, token, avatar }
      });
      return new Response("ok");
    }

    if (url.pathname === "/info") {
      const meta = await this.meta();
      const alive = !!meta && Date.now() - meta.touched < IDLE_MS;
      return new Response(
        JSON.stringify(
          alive
            ? {
                exists: true,
                players: Object.keys(meta.players).length,
                game: meta.game,
                // اسم صاحب الغرفة (لبطاقة رابط الدعوة)
                host: meta.players[meta.host]?.name ?? "",
              }
            : { exists: false },
        ),
        { headers: { "content-type": "application/json" } },
      );
    }

    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);
    this.ctx.acceptWebSocket(server);
    server.serializeAttachment({ seat: -1 });
    return new Response(null, { status: 101, webSocket: client });
  }

  sockets() {
    return this.ctx.getWebSockets().filter((ws) => (ws.deserializeAttachment()?.seat ?? -1) >= 0);
  }

  online() {
    const on = new Set(this.sockets().map((ws) => ws.deserializeAttachment().seat));
    for (const b of this.botSet ?? []) on.add(b);
    return on;
  }

  send(ws, data) {
    try {
      ws.send(typeof data === "string" ? data : JSON.stringify(data));
    } catch (_) {}
  }

  broadcast(data) {
    const s = typeof data === "string" ? data : JSON.stringify(data);
    for (const ws of this.sockets()) this.send(ws, s);
  }

  notice(m, meta, seat) {
    this.broadcast({ t: "notice", m, seat, name: meta.players[seat]?.name ?? "لاعب" });
  }

  roomState(meta) {
    const on = this.online();
    const players = Object.entries(meta.players).map(([seat, p]) => ({
      seat: Number(seat),
      name: p.name,
      avatar: p.avatar ?? "",
      pid: p.pid ?? "",
      on: on.has(Number(seat)),
      bot: !!p.bot,
      skins: p.skins ?? {},
    }));
    players.sort((a, b) => a.seat - b.seat);
    return {
      t: "room",
      code: meta.code,
      host: meta.host,
      game: meta.game,
      crazy: meta.crazy,
      level: meta.level ?? 1,
      public: !!meta.public,
      cap: meta.cap ?? MAX_PLAYERS,
      started: meta.started,
      round: meta.round,
      seats: meta.seats,
      out: meta.out,
      ending: !!meta.endAt,
      votes: meta.votes ?? [], // الغرف العامة: منو وافق على "مرة ثانية"
      autoIn: meta.autoAt ? Math.max(0, meta.autoAt - Date.now()) : 0,
      tour: meta.tour,
      players,
    };
  }

  fixHost(meta, { force = false } = {}) {
    const now = Date.now();
    const on = this.online();
    const exists = meta.players[meta.host] !== undefined;
    const away = meta.gone[meta.host];
    const keep = exists && !force && (on.has(meta.host) || (away !== undefined && now - away < this.hostGraceMs));
    if (keep) return false;
    const candidates = [...on].filter((s) => meta.players[s] && !meta.players[s].bot && s !== meta.host).sort((a, b) => a - b);
    const next = candidates.length ? candidates[0] : exists && on.has(meta.host) ? meta.host : -1;
    if (next === meta.host) return false;
    if (next < 0 && exists) return false;
    meta.host = next;
    if (next >= 0 && !meta.public) this.notice("host", meta, next);
    return true;
  }

  playerOf(meta, seat) {
    return meta.seats.indexOf(seat);
  }

  /// الغرف العامة: نبلّغ قائمة اللعب السريع شكد بيها ناس
  async report(meta) {
    if (!meta.public || !this.env.MATCH) return;
    const n = Object.keys(meta.players).length;
    const max = quickMax(meta.game) ?? 2;
    const open = !meta.started && n < max ? "1" : "0";
    try {
      const mm = this.env.MATCH.get(this.env.MATCH.idFromName("mm"));
      const ps = Object.values(meta.players);
      await mm.fetch("https://mm/update", {
        method: "POST",
        body: JSON.stringify({
          code: meta.code,
          game: meta.game,
          n,
          max,
          open: open === "1",
          pids: ps.map((p) => p.pid).filter(Boolean),
          avoid: ps.flatMap((p) => p.avoid ?? []),
        }),
      });
    } catch (_) {}
  }

  /// الغرف العامة: إذا اكتملت عدّ تنازلي 5 ثواني (الكل يشوف خصمه ويگدر يطلع)،
  /// وإذا بيها اثنين أو أكثر ومو كاملة تبدي بعد 12 ثانية
  autoStart(meta) {
    if (!meta.public || meta.started) {
      meta.autoAt = 0;
      return false;
    }
    const n = [...this.online()].filter((s) => meta.players[s]).length;
    const max = quickMax(meta.game) ?? 2;
    if (n >= max) {
      meta.fillBot = false;
      const at = Date.now() + this.fullStartMs;
      if (!meta.autoAt || meta.autoAt > at) meta.autoAt = at;
    } else if (n >= 2) {
      // وصل لاعب حقيقي: نلغي وقت الكمبيوتر ونحسب من جديد
      if (meta.fillBot) meta.autoAt = 0;
      meta.fillBot = false;
      if (!meta.autoAt) meta.autoAt = Date.now() + this.autoStartMs;
    } else if (n === 1 && globalThis.lamma.bots(meta.game) && gameFits(meta.game, 2)) {
      // واحد بس ينتظر: بعد 20 ثانية يكمّل وياه الكمبيوتر
      meta.fillBot = true;
      if (!meta.autoAt) meta.autoAt = Date.now() + this.botFillMs;
    } else {
      meta.fillBot = false;
      meta.autoAt = 0;
    }
    return meta.autoAt && Date.now() >= meta.autoAt;
  }

  // ------------------------------------------------------------ اللعبة

  /// [player]: لألعاب بيها معلومات مخفية (المحيبس) كل لاعب ياخذ نسخته (-1 = متفرج)
  stateMsg(events, player = -1) {
    const s = this.game.secret() ? this.game.stateFor(player) : this.game.state();
    return `{"t":"state","s":${s},"ev":${events ?? this.game.events()}}`;
  }

  /// يدز الحالة للكل. إذا اللعبة بيها أسرار: كل واحد نسخته
  sendState(events) {
    if (!this.game) return;
    const ev = events ?? this.game.events();
    if (!this.game.secret()) return this.broadcast(this.stateMsg(ev));
    const seats = this.matchSeats ?? [];
    for (const ws of this.sockets()) this.send(ws, this.stateMsg(ev, seats.indexOf(ws.deserializeAttachment().seat)));
  }

  /// حالة لواحد (لمّن يدخل أو يرجع)
  stateFor(meta, seat) {
    return this.stateMsg("[]", meta.seats.indexOf(seat));
  }

  async flush() {
    if (!this.game) return;
    this.sendState();
    await this.saveGame();
  }

  startLoop() {
    // اللعبة خلصت: ماكو شي يتحرك، فما نخلي الغرفة صاحية تحفظ على الفاضي
    if (this.timer || !this.game || this.game.over()) return;
    const hz = this.game.tickHz();
    if (hz <= 0) return;
    const dt = 1 / hz;
    let last = Date.now();
    let acc = 0;
    this.timer = setInterval(() => {
      if (!this.game) return this.stopLoop();
      const now = Date.now();
      acc += Math.min(0.25, (now - last) / 1000);
      last = now;
      let steps = 0;
      while (acc >= dt && steps < 8) {
        this.game.step(dt);
        acc -= dt;
        steps++;
      }
      if (this.botTick()) steps++;
      if (steps > 0) this.sendState();
      if (now - this.lastSave > SAVE_EVERY_MS) this.saveGame();
      this.watchOver();
      // خلصت: آخر حالة تنحفظ والحلقة توگف («مرة ثانية» ترجع تشغّلها)
      if (this.game?.over()) {
        this.stopLoop();
        this.ctx.waitUntil(this.saveGame());
      }
    }, 1000 / hz);
  }

  stopLoop() {
    if (this.timer) clearInterval(this.timer);
    this.timer = null;
  }

  async syncLoop(meta) {
    if (!meta.started || !(await this.ensureGame(meta))) return this.stopLoop();
    const on = this.online();
    // لازم شخص حقيقي واحد على الأقل (الكمبيوتر ما يلعب وحده)
    // بطولة العائلة: يكفي واحد حقيقي بالغرفة يتفرج (حتى كمبيوتر ضد كمبيوتر يكمل)
    const anyone = meta.tour?.pairs
      ? [...on].some((s) => meta.players[s] && !this.isBot(meta, s))
      : meta.seats.some((s) => on.has(s) && !meta.out.includes(s) && !this.isBot(meta, s));
    if (anyone && !meta.endAt) this.startLoop();
    else this.stopLoop();
  }

  /// لمّن تخلص اللعبة (بالبطولة نحسب النقاط)
  watchOver() {
    const over = !!this.game && this.game.over();
    if (over && !this.overSeen) {
      this.overSeen = true;
      this.ctx.waitUntil(
        (async () => {
          const meta = await this.meta();
          if (meta && this.scoreTour(meta)) {
            // بطولة العائلة: المباراة الجاية تبدي وحدها (أو ينضغط «التالي» قبلها)
            if (meta.tour.pairs && meta.started && !meta.endAt) meta.endAt = Date.now() + FAMILY_NEXT_MS;
            await this.saveMeta(meta);
            this.broadcast(this.roomState(meta));
          }
        })(),
      );
    } else if (!over) {
      this.overSeen = false;
    }
  }

  /// نقاط البطولة لهالجولة (مرة وحدة)
  scoreTour(meta) {
    const t = meta.tour;
    if (!t || t.done || !this.game || !this.game.over() || t.scored === meta.round) return false;
    // ألعاب الفرق: كل الفريق الفائز ياخذ النقاط
    const ws = JSON.parse(this.game.winners()).filter((w) => meta.seats[w] !== undefined);
    if (ws.length) {
      for (const w of ws) t.pts[meta.seats[w]] = (t.pts[meta.seats[w]] ?? 0) + 3;
    } else {
      for (const s of meta.seats) if (!meta.out.includes(s)) t.pts[s] = (t.pts[s] ?? 0) + 1;
    }
    t.scored = meta.round;
    if (t.idx >= t.games.length - 1) t.done = true;
    return true;
  }

  /// بطولة العائلة: المباراة الجاية اللي لاعبيها بعدهم بالغرفة (اللي طلع يخسر وخصمه ياخذ 3)
  familyNext(meta) {
    const t = meta.tour;
    while (t.idx < t.games.length) {
      const pair = t.pairs[t.idx];
      const here = pair.filter((s) => meta.players[s]);
      if (here.length === 2) {
        meta.game = t.games[t.idx];
        return pair;
      }
      for (const s of here) t.pts[s] = (t.pts[s] ?? 0) + 3;
      t.idx += 1;
    }
    t.idx = t.games.length - 1;
    t.done = true;
    return null;
  }

  /// بطولة العائلة: نروح للمباراة الجاية، أو نرجع للغرفة ويا الترتيب إذا خلصت
  async familyAdvance(meta) {
    const t = meta.tour;
    this.scoreTour(meta);
    if (!t.done) {
      t.idx += 1;
      const pair = this.familyNext(meta);
      if (pair) {
        this.newMatch(meta, pair);
        await this.afterChange(meta);
        return;
      }
    }
    await this.endMatch(meta);
  }

  /// يبدي مباراة جديدة بهالمقاعد
  newMatch(meta, seats) {
    meta.started = true;
    meta.round += 1;
    meta.seats = seats;
    meta.out = [];
    meta.offlineSince = {};
    meta.endAt = 0;
    meta.autoAt = 0;
    meta.votes = [];
    const seed = Math.floor(Math.random() * 2 ** 31);
    this.stopLoop();
    this.overSeen = false;
    this.game = globalThis.lamma.create(meta.game, seats.length, meta.crazy, seed, meta.level ?? 1);
    this.matchSeats = seats;
    this.botAt = {};
    this.prepBots(meta);
  }

  async afterChange(meta) {
    await this.saveMeta(meta);
    this.broadcast(this.roomState(meta));
    await this.flush();
    await this.syncLoop(meta);
    await this.report(meta);
  }

  async playerGone(meta, seat, now) {
    const p = this.playerOf(meta, seat);
    if (!meta.started || p < 0 || meta.out.includes(seat)) return;
    const g = await this.ensureGame(meta);
    if (!g) return;
    if (now) {
      meta.out.push(seat);
      delete meta.offlineSince[seat];
      g.forfeit(p);
      this.scoreTour(meta);
    } else {
      meta.offlineSince[seat] = Date.now();
      g.connection(p, false);
    }
    await this.flush();
  }

  checkMatch(meta) {
    if (!meta.started || meta.endAt) return;
    // الغرف العامة: اللي طلع خسر (forfeit) والباقي يشوف النتيجة ويختار: خصم جديد أو الرئيسية
    if (meta.public) return;
    const left = meta.seats.filter((s) => !meta.out.includes(s) && meta.players[s]);
    if (left.length < 2 || (!meta.tour?.pairs && !left.some((s) => !this.isBot(meta, s)))) {
      meta.endAt = Date.now() + this.endDelayMs;
      this.stopLoop();
    }
  }

  async endMatch(meta) {
    meta.started = false;
    meta.out = [];
    meta.offlineSince = {};
    meta.endAt = 0;
    this.stopLoop();
    this.game = null;
    await this.ctx.storage.delete("game");
    this.fixHost(meta);
    await this.saveMeta(meta);
    this.broadcast(this.roomState(meta));
    await this.report(meta);
  }

  async removePlayer(meta, seat, { kicked = false } = {}) {
    if (meta.players[seat] === undefined) return;
    if (meta.players[seat].bot) {
      // الكمبيوتر: ينشال بدون منع
      if (meta.started && this.playerOf(meta, seat) >= 0) await this.playerGone(meta, seat, true);
      delete meta.players[seat];
      this.trackBots(meta);
      this.checkMatch(meta);
      return;
    }
    if (meta.started && this.playerOf(meta, seat) >= 0) await this.playerGone(meta, seat, true);
    this.notice(kicked ? "kicked" : "left", meta, seat);
    if (kicked) {
      meta.banned.push(meta.players[seat].token);
      for (const ws of this.sockets()) {
        if (ws.deserializeAttachment().seat === seat) {
          this.send(ws, { t: "err", m: "kicked" });
          ws.serializeAttachment({ seat: -1 });
          try {
            ws.close(4003, "kicked");
          } catch (_) {}
        }
      }
    }
    delete meta.players[seat];
    delete meta.gone[seat];
    delete meta.offlineSince[seat];
    if (meta.host === seat) this.fixHost(meta, { force: true });
    this.checkMatch(meta);
  }

  // ------------------------------------------------------------ الرسائل

  async webSocketMessage(ws, raw) {
    let msg;
    // حد لحجم الرسالة (حماية من رسائل ضخمة)
    if (typeof raw === "string" ? raw.length > 16384 : (raw?.byteLength ?? 0) > 16384) return;
    try {
      msg = JSON.parse(raw);
    } catch (_) {
      return;
    }
    if (msg === null || typeof msg !== "object") return;
    if (msg.t === "ping") return this.send(ws, { t: "pong" });

    // الدخول: الرقم العام والمنع ينحسبون قبل ما نقرا حالة الغرفة.
    // (أي await مو تخزين يخلّي رسائل ثانية تدخل بالنص، فإذا قريناها قبل ممكن نكتب فوق تغييراتهم)
    let pre = null;
    if (msg.t === "join") {
      const pid = await pidOf(String(msg.token ?? "").slice(0, 40));
      let ban = null;
      const m0 = await this.meta();
      if (m0?.public && pid && this.env.MOD) {
        ban = (await (await this.env.MOD.get(this.env.MOD.idFromName("mod")).fetch(`https://mod/check?pid=${pid}&peek=1`)).json()).banned;
      }
      pre = { pid, ban };
    }

    const meta = await this.meta();
    if (!meta) {
      this.send(ws, { t: "err", m: "notfound" });
      try {
        ws.close(4004, "notfound");
      } catch (_) {}
      return;
    }
    const me = ws.deserializeAttachment() ?? { seat: -1 };

    if (msg.t === "join") return this.onJoin(ws, meta, msg, pre);
    if (me.seat < 0 || meta.players[me.seat] === undefined) return;

    const isHost = me.seat === meta.host && !meta.public;
    const p = this.playerOf(meta, me.seat);
    const playing = meta.started && p >= 0 && !meta.out.includes(me.seat);

    switch (msg.t) {
      case "cfg":
        if (!isHost || meta.started) return;
        meta.game = typeof msg.game === "string" ? msg.game.slice(0, 20) : null;
        meta.crazy = !!msg.crazy;
        if (Number.isInteger(msg.level)) meta.level = Math.max(0, Math.min(2, msg.level));
        meta.tour = null;
        // لعبة ما يلعبها الكمبيوتر: نشيل الكمبيوترات
        if (!meta.game || !globalThis.lamma.bots(meta.game)) {
          for (const [st, pl] of Object.entries(meta.players)) if (pl.bot) delete meta.players[st];
        }
        await this.saveMeta(meta);
        this.broadcast(this.roomState(meta));
        return;

      case "bot": {
        // صاحب الغرفة يضيف كمبيوتر بمقعد فاضي (الغرف الخاصة، والألعاب اللي يلعبها)
        if (!isHost || meta.started || meta.public || !meta.game || !globalThis.lamma.bots(meta.game)) return;
        const taken = new Set(Object.keys(meta.players).map(Number));
        const max = Math.min(meta.cap ?? MAX_PLAYERS, GAME_MAX[meta.game] ?? MAX_PLAYERS);
        if (taken.size >= max) return this.send(ws, { t: "err", m: "full" });
        let seat = -1;
        for (let st = 0; st < MAX_PLAYERS && seat < 0; st++) if (!taken.has(st)) seat = st;
        if (seat < 0) return;
        const k = Object.values(meta.players).filter((pl) => pl.bot).length + 1;
        meta.players[seat] = { name: k === 1 ? "الكمبيوتر" : "كمبيوتر " + k, token: "", avatar: "🤖", pid: "", bot: true };
        await this.saveMeta(meta);
        this.broadcast(this.roomState(meta));
        return;
      }

      case "cap": {
        // صاحب الغرفة يحدد أكثر عدد لاعبين (ما يقل عن اللي موجودين)
        if (!isHost || meta.started) return;
        const n = Math.round(Number(msg.n));
        if (!Number.isFinite(n)) return;
        meta.cap = Math.max(2, Math.min(MAX_PLAYERS, Math.max(n, Object.keys(meta.players).length)));
        await this.saveMeta(meta);
        this.broadcast(this.roomState(meta));
        return;
      }

      case "start": {
        if (!isHost || meta.started || !meta.game) return;
        if (!globalThis.lamma.supports(meta.game)) return this.send(ws, { t: "err", m: "unsupported" });
        const seats = [...this.online()].filter((s) => meta.players[s]).sort((a, b) => a - b);
        if (seats.length < (GAME_MIN[meta.game] ?? 2)) return this.send(ws, { t: "err", m: "few" });
        if (!gameFits(meta.game, seats.length)) return this.send(ws, { t: "err", m: "many" });
        meta.tour = null;
        this.newMatch(meta, seats);
        await this.afterChange(meta);
        return;
      }

      case "tour": {
        // بطولة: قائمة ألعاب تنلعب ورا بعض
        // family: بطولة العائلة (3-8 يلعبون ألعاب الاثنين بالدور، كل واحد مباراتين)
        if (!isHost || meta.started || !Array.isArray(msg.games)) return;
        const seats = [...this.online()].filter((s) => meta.players[s]).sort((a, b) => a - b);
        if (seats.length < 2) return this.send(ws, { t: "err", m: "few" });
        const family = msg.family === true && seats.length >= 3;
        const games = msg.games
          .filter((g) => typeof g === "string" && gameFits(g, family ? 2 : seats.length) && globalThis.lamma.supports(g))
          .filter((g) => !seats.some((st) => this.isBot(meta, st)) || globalThis.lamma.bots(g))
          .slice(0, 6);
        if (games.length < (family ? 1 : 2)) return this.send(ws, { t: "err", m: "tour" });
        if (family) {
          const pairs = familyPairs(seats);
          meta.tour = { games: pairs.map((_, k) => games[k % games.length]), idx: 0, pts: Object.fromEntries(seats.map((s) => [s, 0])), scored: -1, done: false, pairs };
          meta.crazy = false;
          this.newMatch(meta, this.familyNext(meta));
          await this.afterChange(meta);
          return;
        }
        meta.tour = { games, idx: 0, pts: {}, scored: -1, done: false };
        meta.game = games[0];
        meta.crazy = false;
        this.newMatch(meta, seats);
        await this.afterChange(meta);
        return;
      }

      case "in": {
        if (!playing || meta.endAt || typeof msg.d !== "object" || msg.d === null) return;
        const g = await this.ensureGame(meta);
        if (!g) return;
        g.input(p, JSON.stringify(msg.d));
        if (g.tickHz() <= 0) {
          await this.flush();
          this.watchOver();
        }
        return;
      }

      case "again": {
        // بطولة العائلة: أي واحد بالغرفة (حتى اللي يتفرج) يگدر يبدي المباراة الجاية بعد النتيجة
        const fam = !!meta.tour?.pairs;
        if (!meta.started || (!playing && !fam) || (meta.endAt && !fam)) return;
        const g = await this.ensureGame(meta);
        if (!g || !g.over()) return;
        if (fam) {
          meta.endAt = 0;
          await this.familyAdvance(meta);
          return;
        }
        this.scoreTour(meta);
        const t = meta.tour;
        // بطولة خلصت: الكل يرجع للغرفة ويشوفون الترتيب
        if (t && t.done) {
          await this.endMatch(meta);
          return;
        }
        const on = this.online();
        if (meta.public) {
          // الغرف العامة: مرة ثانية بس إذا الكل وافقوا (والخصم بعده موجود)
          const active = meta.seats.filter((s) => meta.players[s] && !meta.out.includes(s) && on.has(s));
          // الكمبيوتر يوافق دائماً
          meta.votes = [...new Set([...(meta.votes ?? []), me.seat, ...active.filter((s) => this.isBot(meta, s))])].filter((s) => active.includes(s));
          if (active.length < 2 || !active.every((s) => meta.votes.includes(s))) {
            await this.saveMeta(meta);
            this.broadcast(this.roomState(meta));
            return;
          }
          meta.votes = [];
          if (active.length !== meta.seats.length) {
            this.newMatch(meta, active);
          } else {
            g.again();
            meta.round += 1;
            this.overSeen = false;
          }
          await this.afterChange(meta);
          return;
        }
        const keep = meta.seats.filter((s) => meta.players[s] && (!meta.out.includes(s) || on.has(s)));
        const changed = keep.length !== meta.seats.length || meta.out.some((s) => keep.includes(s));
        if (t) {
          // اللعبة الجاية بالبطولة
          t.idx += 1;
          meta.game = t.games[t.idx];
          this.newMatch(meta, keep.length >= 2 ? keep : meta.seats);
        } else if (changed && keep.length >= 2) {
          this.newMatch(meta, keep);
        } else {
          g.again();
          meta.round += 1;
          this.overSeen = false;
        }
        await this.afterChange(meta);
        return;
      }

      case "lobby":
        if (!isHost || !meta.started) return;
        if (meta.tour && !meta.tour.done) meta.tour = null;
        await this.endMatch(meta);
        return;

      case "kick": {
        const seat = Number(msg.seat);
        if (!isHost || seat === me.seat || meta.players[seat] === undefined) return;
        await this.removePlayer(meta, seat, { kicked: true });
        await this.saveMeta(meta);
        this.broadcast(this.roomState(meta));
        await this.syncLoop(meta);
        await this.report(meta);
        return;
      }

      case "host": {
        const seat = Number(msg.seat);
        if (!isHost || seat === me.seat || !this.online().has(seat) || meta.players[seat] === undefined || meta.players[seat].bot) return;
        meta.host = seat;
        this.notice("host", meta, seat);
        await this.saveMeta(meta);
        this.broadcast(this.roomState(meta));
        return;
      }

      case "report": {
        // إبلاغ عن لاعب: بالغرف العامة بس، والسيرفر يتأكد إنهم بنفس الغرفة
        const seat = Number(msg.seat);
        const target = meta.players[seat];
        const reason = String(msg.r ?? "");
        if (!meta.public || !target || seat === me.seat || !REPORT_REASONS[reason] || !this.env.MOD) return;
        const by = meta.players[me.seat]?.pid;
        if (!by || !target.pid) return;
        await this.env.MOD.get(this.env.MOD.idFromName("mod")).fetch("https://mod/report", {
          method: "POST",
          body: JSON.stringify({ pid: target.pid, name: target.name, by, reason, code: meta.code }),
        });
        return;
      }

      case "emo": {
        // تفاعل سريع (رقم من قائمة ثابتة، مو نص حر)
        const i = Number(msg.i);
        if (!Number.isInteger(i) || i < 0 || i >= EMOJIS) return;
        const now = Date.now();
        if (now - (this.lastEmo[me.seat] ?? 0) < 600) return;
        this.lastEmo[me.seat] = now;
        this.broadcast({ t: "emo", seat: me.seat, i });
        return;
      }

      case "quit":
        if (!playing) return;
        await this.playerGone(meta, me.seat, true);
        this.notice("quit", meta, me.seat);
        this.checkMatch(meta);
        await this.saveMeta(meta);
        this.broadcast(this.roomState(meta));
        await this.syncLoop(meta);
        return;

      case "leave":
        await this.removePlayer(meta, me.seat);
        ws.serializeAttachment({ seat: -1 });
        this.autoStart(meta);
        await this.saveMeta(meta);
        this.broadcast(this.roomState(meta));
        try {
          ws.close(1000, "bye");
        } catch (_) {}
        await this.syncLoop(meta);
        await this.report(meta);
        return;
    }
  }

  async onJoin(ws, meta, msg, pre) {
    const name = String(msg.name ?? "").trim().slice(0, 14) || "لاعب";
    const avatar = String(msg.avatar ?? "").slice(0, 8);
    const token = String(msg.token ?? "").slice(0, 40);
    if (token && meta.banned.includes(token)) return this.send(ws, { t: "err", m: "kicked" });
    // اسم ممنوع: التطبيق يطلب منه يغيّره
    if (globalThis.lamma.badName(name)) return this.send(ws, { t: "err", m: "name" });
    // الرقم العام والمنع انحسبوا قبل (pre)، حتى ما يصير await هنا
    const pid = pre?.pid ?? "";
    // الغرف العامة: الممنوع ما يدخل
    if (meta.public && pre?.ban) return this.send(ws, { t: "err", m: "banned", ...pre.ban });
    const avoid = meta.public ? cleanPids(msg.avoid) : [];
    const skins = cleanSkins(msg.skins);
    let seat = -1;
    for (const [s, p] of Object.entries(meta.players)) {
      if (token && p.token === token) seat = Number(s);
    }
    if (seat >= 0) {
      for (const other of this.sockets()) {
        if (other !== ws && other.deserializeAttachment().seat === seat) {
          other.serializeAttachment({ seat: -1 });
          try {
            other.close(4000, "replaced");
          } catch (_) {}
        }
      }
      meta.players[seat].name = name;
      meta.players[seat].avatar = avatar;
      meta.players[seat].pid = pid;
      meta.players[seat].avoid = avoid;
      meta.players[seat].skins = skins;
    } else {
      const taken = new Set(Object.keys(meta.players).map(Number));
      const max = meta.public ? quickMax(meta.game) ?? MAX_PLAYERS : meta.cap ?? MAX_PLAYERS;
      if (taken.size >= max) return this.send(ws, { t: "err", m: "full" });
      for (let s = 0; s < MAX_PLAYERS && seat < 0; s++) if (!taken.has(s)) seat = s;
      if (seat < 0) return this.send(ws, { t: "err", m: "full" });
      meta.players[seat] = { name, token, avatar, pid, avoid, skins };
      if (meta.host >= 0) this.notice("joined", meta, seat);
    }
    delete meta.gone[seat];
    ws.serializeAttachment({ seat });
    if (meta.host < 0 || meta.players[meta.host] === undefined) meta.host = seat;
    this.fixHost(meta);

    const p = this.playerOf(meta, seat);
    if (meta.started && p >= 0 && meta.offlineSince[seat] !== undefined) {
      delete meta.offlineSince[seat];
      const g = await this.ensureGame(meta);
      if (g) g.connection(p, true);
    }
    const go = this.autoStart(meta);
    this.send(ws, { t: "you", seat });
    if (go) {
      const seats = [...this.online()].filter((s) => meta.players[s]).sort((a, b) => a - b);
      this.newMatch(meta, seats);
      await this.afterChange(meta);
      return;
    }
    await this.saveMeta(meta);
    this.broadcast(this.roomState(meta));
    if (meta.started && (await this.ensureGame(meta))) this.send(ws, this.stateFor(meta, seat));
    await this.syncLoop(meta);
    await this.report(meta);
  }

  async webSocketClose(ws) {
    const me = ws.deserializeAttachment() ?? { seat: -1 };
    ws.serializeAttachment({ seat: -1 });
    const meta = await this.meta();
    if (!meta || me.seat < 0 || meta.players[me.seat] === undefined) return;
    if (!this.online().has(me.seat)) {
      meta.gone[me.seat] = Date.now();
      await this.playerGone(meta, me.seat, false);
    }
    this.autoStart(meta);
    await this.saveMeta(meta);
    this.broadcast(this.roomState(meta));
    await this.syncLoop(meta);
  }

  async webSocketError(ws) {
    await this.webSocketClose(ws);
  }

  async alarm() {
    this.alarmAt = 0; // رن، فالجاي لازم ينكتب
    const meta = await this.meta();
    if (!meta) return;
    const now = Date.now();
    for (const [seat, since] of Object.entries(meta.offlineSince)) {
      if (now - since >= this.forfeitMs) {
        await this.playerGone(meta, Number(seat), true);
        this.checkMatch(meta);
      }
    }
    if (meta.endAt && now >= meta.endAt) {
      meta.endAt = 0;
      if (meta.tour?.pairs && meta.started) await this.familyAdvance(meta);
      else await this.endMatch(meta);
    }
    this.fixHost(meta);
    if (!meta.started) {
      for (const [seat, since] of Object.entries(meta.gone)) {
        if (now - since >= this.dropMs(meta) && !this.online().has(Number(seat))) {
          delete meta.players[seat];
          delete meta.gone[seat];
        }
      }
      if (meta.players[meta.host] === undefined) this.fixHost(meta, { force: true });
      // الغرف العامة: وقت البداية التلقائية
      if (this.autoStart(meta)) {
        if (meta.fillBot) {
          // مقعد فاضي للكمبيوتر
          const taken = new Set(Object.keys(meta.players).map(Number));
          let seat = 0;
          while (taken.has(seat)) seat++;
          meta.players[seat] = { name: "الكمبيوتر", token: "", avatar: "🤖", pid: "", bot: true };
          meta.fillBot = false;
          this.trackBots(meta);
        }
        const seats = [...this.online()].filter((s) => meta.players[s]).sort((a, b) => a - b);
        if (seats.length >= 2) {
          this.newMatch(meta, seats);
          await this.afterChange(meta);
          return;
        }
      }
      await this.report(meta);
    }
    if (now - meta.touched >= IDLE_MS && this.sockets().length === 0) {
      this.stopLoop();
      await this.ctx.storage.deleteAll();
      if (meta.public) {
        meta.started = true; // تنشال من قائمة اللعب السريع
        await this.report(meta);
      }
      return;
    }
    await this.saveMeta(meta, { touch: false });
    this.broadcast(this.roomState(meta));
    await this.syncLoop(meta);
  }
}

// ================================================================ الإبلاغات والمنع

/// وحدة لكل السيرفر: الإبلاغات، المخالفات، والمنع من اللعب ويا الغرباء.
/// المخالفة: 3 أشخاص مختلفين بلّغوا عن نفس الجهاز خلال يوم (بعد آخر مخالفة). كل مبلّغ ينحسب مرة باليوم.
export class Mod {
  constructor(ctx, env) {
    this.ctx = ctx;
    this.env = env;
  }

  async rec(pid) {
    return (await this.ctx.storage.get("t:" + pid)) ?? { reports: [], strikes: 0, last: 0, until: 0, reason: "", perm: false, warn: false, name: "" };
  }

  async fetch(req) {
    const url = new URL(req.url);
    const now = Date.now();

    if (url.pathname === "/report") {
      const r = await req.json();
      if (!r.pid || !r.by || r.pid === r.by || !REPORT_REASONS[r.reason]) return json({ ok: false });
      const t = await this.rec(r.pid);
      t.name = String(r.name ?? "").slice(0, 14);
      t.reports = t.reports.filter((x) => now - x.at < 7 * DAY_MS);
      if (t.reports.some((x) => x.by === r.by && now - x.at < DAY_MS)) return json({ ok: true, dup: true });
      t.reports.push({ by: r.by, reason: r.reason, at: now, code: r.code });
      t.reports = t.reports.slice(-50);
      // البلاغات من آخر يوم وبعد آخر مخالفة، من أشخاص مختلفين
      const win = t.reports.filter((x) => now - x.at < DAY_MS && x.at > t.last);
      const people = new Set(win.map((x) => x.by));
      if (people.size >= 3) {
        t.strikes += 1;
        t.last = now;
        const count = {};
        for (const x of win) count[x.reason] = (count[x.reason] ?? 0) + 1;
        t.reason = Object.entries(count).sort((a, b) => b[1] - a[1])[0][0];
        const step = BAN_STEPS[Math.min(t.strikes - 1, BAN_STEPS.length - 1)];
        if (step === 0) t.warn = true;
        else t.until = Math.max(t.until, now + step);
      }
      await this.ctx.storage.put("t:" + r.pid, t);
      // قائمة الإدارة
      const recent = (await this.ctx.storage.get("recent")) ?? [];
      recent.push({ pid: r.pid, name: t.name, reason: r.reason, at: now, code: r.code });
      await this.ctx.storage.put("recent", recent.slice(-300));
      const idx = new Set((await this.ctx.storage.get("idx")) ?? []);
      idx.add(r.pid);
      await this.ctx.storage.put("idx", [...idx].slice(-1000));
      return json({ ok: true, strikes: t.strikes });
    }

    if (url.pathname === "/check") {
      const pid = url.searchParams.get("pid") ?? "";
      const t = (await this.ctx.storage.get("t:" + pid)) ?? null;
      if (!t) return json({ banned: null, warn: null });
      const banned = t.perm || t.until > now ? { until: t.perm ? 0 : t.until, perm: !!t.perm, reason: REPORT_REASONS[t.reason] ?? "" } : null;
      let warn = null;
      // التنبيه يطلع مرة وحدة (إلا إذا بس نتأكد، peek)
      if (!banned && t.warn) {
        warn = WARN_TEXT;
        if (url.searchParams.get("peek") !== "1") {
          t.warn = false;
          await this.ctx.storage.put("t:" + pid, t);
        }
      }
      return json({ banned, warn });
    }

    if (url.pathname === "/admin") {
      const idx = (await this.ctx.storage.get("idx")) ?? [];
      const people = [];
      for (const pid of idx) {
        const t = await this.rec(pid);
        people.push({ pid, name: t.name, strikes: t.strikes, until: t.until, perm: t.perm, reason: t.reason, reports: t.reports.length });
      }
      people.sort((a, b) => Number(b.perm) - Number(a.perm) || b.strikes - a.strikes || b.reports - a.reports);
      return json({ now, people, recent: ((await this.ctx.storage.get("recent")) ?? []).slice(-100).reverse() });
    }

    if (url.pathname === "/admin/act") {
      const a = await req.json();
      if (!/^[0-9a-f]{16}$/.test(a.pid ?? "")) return json({ ok: false });
      const t = await this.rec(a.pid);
      if (a.act === "ban") t.perm = true;
      if (a.act === "unban") {
        t.perm = false;
        t.until = 0;
        t.warn = false;
      }
      if (a.act === "clear") {
        t.perm = false;
        t.until = 0;
        t.warn = false;
        t.strikes = 0;
        t.reports = [];
        t.last = now;
      }
      await this.ctx.storage.put("t:" + a.pid, t);
      const idx = new Set((await this.ctx.storage.get("idx")) ?? []);
      idx.add(a.pid);
      await this.ctx.storage.put("idx", [...idx]);
      return json({ ok: true });
    }
    return new Response("?", { status: 404 });
  }
}

function esc(x) {
  return String(x ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
}

/// صفحة الإدارة البسيطة
function adminPage(d, key) {
  const when = (t) => (t ? new Date(t).toISOString().replace("T", " ").slice(0, 16) : "");
  const status = (p) => (p.perm ? "منع نهائي" : p.until > d.now ? "ممنوع لحد " + when(p.until) : p.strikes ? "مخالفات: " + p.strikes : "");
  const btn = (pid, act, label) =>
    `<form method="post" action="/admin/act" style="display:inline"><input type="hidden" name="key" value="${esc(key)}"><input type="hidden" name="pid" value="${esc(pid)}"><input type="hidden" name="act" value="${act}"><button>${label}</button></form>`;
  const rows = d.people
    .map(
      (p) =>
        `<tr><td>${esc(p.name)}</td><td><code>${esc(p.pid)}</code></td><td>${p.reports}</td><td>${esc(status(p))}</td><td>${esc(REPORT_REASONS[p.reason] ?? "")}</td><td>${
          p.perm ? btn(p.pid, "unban", "رفع المنع") : btn(p.pid, "ban", "منع نهائي") + (p.until > d.now ? btn(p.pid, "unban", "رفع المنع") : "")
        } ${btn(p.pid, "clear", "تصفير")}</td></tr>`,
    )
    .join("");
  const recent = d.recent
    .map((r) => `<tr><td>${when(r.at)}</td><td>${esc(r.name)}</td><td><code>${esc(r.pid)}</code></td><td>${esc(REPORT_REASONS[r.reason])}</td><td>${esc(r.code)}</td></tr>`)
    .join("");
  return `<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>لمّة - الإدارة</title><style>body{font-family:sans-serif;background:#0b0e1a;color:#eee;margin:16px}table{border-collapse:collapse;width:100%;margin-bottom:24px}
td,th{border-bottom:1px solid #333;padding:6px;text-align:right;font-size:14px}button{margin:2px;padding:4px 8px}code{font-size:12px;color:#aab}</style></head><body>
<h2>اللاعبون المُبلَّغ عنهم</h2><table><tr><th>الاسم</th><th>الرقم</th><th>بلاغات</th><th>الحالة</th><th>السبب</th><th></th></tr>${rows}</table>
<h2>آخر البلاغات</h2><table><tr><th>الوقت (UTC)</th><th>الاسم</th><th>الرقم</th><th>السبب</th><th>الغرفة</th></tr>${recent}</table></body></html>`;
}
