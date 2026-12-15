// Trideta photos on Cloudflare R2 (student passports, staff photos, school logos).
// - upload: checks who the user is and what they may upload, that the file
//   really is a small JPEG/PNG, then stores it privately in R2 and returns the
//   key the app saves in the database ("r2:photos/...").
// - view: for a batch of keys, returns short-lived private links for the ones
//   the user may see:
//     * Trideta super admins: everything.
//     * School staff: their own school's photos.
//     * Parents: their own children's photos, plus their children's school
//       logo and staff photos.
// The R2 keys live only here, as Supabase secrets. They are never in the app.
import { AwsClient } from "npm:aws4fetch@1.0.20";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const KINDS = ["student_passports", "staff_passports", "school_logos", "public_media"] as const;
type Kind = typeof KINDS[number];
const MAX_BYTES = 512 * 1024;
const VIEW_SECONDS = 3600;
const MAX_KEYS = 100;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
// r2:photos/<kind>/<school_id>/<uuid>.<jpg|png> (old copied photos may also be webp, gif, bmp, avif or heic)
const KEY = /^r2:photos\/(student_passports|staff_passports|school_logos|public_media)\/([0-9a-f-]{36})\/([0-9a-f-]{36})\.(jpg|png|webp|gif|bmp|avif|heic)$/i;
const STAFF_ROLES = ["admin", "principal", "teacher", "bursar", "finance"];

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });

  try {
    // -------------------------------------------------------------- file
    // Sends one photo from R2 through this Supabase address. Phones on some
    // networks reach R2's own storage address very slowly (minutes), while
    // this address is fast. The link is short-lived and signed by this
    // function (see fileLink), so no sign-in header is needed to open it.
    {
      const u = new URL(req.url);
      if (u.searchParams.get("action") === "file" && (req.method === "GET" || req.method === "HEAD")) {
        return await serveFile(u);
      }
    }

    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) return json({ error: "Not signed in" }, 401);

    const supaUrl = Deno.env.get("SUPABASE_URL")!;
    const anon = Deno.env.get("SUPABASE_ANON_KEY")!;
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const account = Deno.env.get("R2_ACCOUNT_ID");
    const accessKeyId = Deno.env.get("R2_ACCESS_KEY_ID");
    const secretAccessKey = Deno.env.get("R2_SECRET_ACCESS_KEY");
    const bucket = Deno.env.get("R2_BUCKET");
    if (!account || !accessKeyId || !secretAccessKey || !bucket) {
      return json({ error: "STORAGE_NOT_CONFIGURED" }, 503);
    }
    const aws = new AwsClient({ accessKeyId, secretAccessKey, service: "s3", region: "auto" });
    const endpoint = `https://${account}.r2.cloudflarestorage.com/${bucket}`;

    const url = new URL(req.url);
    const action = url.searchParams.get("action");
    const db = createClient(supaUrl, service, { auth: { persistSession: false, autoRefreshToken: false } });

    // ----------------------------------------------------------- migrate
    // Copies photos from the old Supabase buckets to R2 (copy only; the old
    // files and the database links are not touched). Each copy is read back
    // from R2 and checked by size and SHA-256 before it is recorded in
    // storage_migration. Only a Trideta super admin can run it.
    if (action === "migrate" && req.method === "POST") {
      let permitted = false;
      {
        const uc = createClient(supaUrl, anon, {
          global: { headers: { Authorization: authHeader } },
          auth: { persistSession: false, autoRefreshToken: false },
        });
        const { data: w } = await uc.auth.getUser();
        if (w?.user) {
          const { data: sa } = await db.from("super_admins").select("id").eq("id", w.user.id).maybeSingle();
          permitted = !!sa;
        }
      }
      if (!permitted) return json({ error: "Not allowed" }, 403);

      const limit = Math.min(Math.max(Number(url.searchParams.get("limit") ?? 20), 1), 50);
      const { data: todo, error: todoErr } = await db.rpc("photo_migration_todo", { p_limit: limit });
      if (todoErr) return json({ error: todoErr.message }, 500);

      const hex = (b: ArrayBuffer) => [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, "0")).join("");
      let copied = 0;
      const failed: { url: string; why: string }[] = [];
      for (const t of (todo ?? []) as { old_url: string; kind: Kind; school_id: string; bucket: string; object_name: string }[]) {
        try {
          const { data: blob, error: dlErr } = await db.storage.from(t.bucket).download(t.object_name);
          if (dlErr || !blob) throw new Error(`download: ${dlErr?.message ?? "empty"}`);
          const bytes = new Uint8Array(await blob.arrayBuffer());
          // Old photos were uploaded as they came off the phone, so some files
          // named .jpg are really WebP, HEIC, GIF and so on. Copy the bytes
          // unchanged and label them by what they really are.
          const fmt = sniffImage(bytes);
          if (!fmt) {
            const head = [...bytes.slice(0, 12)].map((x) => x.toString(16).padStart(2, "0")).join(" ");
            throw new Error(`not a photo (starts ${head || "empty"})`);
          }
          const sha = hex(await crypto.subtle.digest("SHA-256", bytes));
          const path = `photos/${t.kind}/${t.school_id}/${crypto.randomUUID()}.${fmt.ext}`;
          const put = await aws.fetch(`${endpoint}/${path}`, {
            method: "PUT",
            headers: {
              "Content-Type": fmt.type,
              "Cache-Control": "private, max-age=31536000, immutable",
            },
            body: bytes,
          });
          if (!put.ok) throw new Error(`R2 put ${put.status}`);
          // Read it back and compare.
          const back = await aws.fetch(`${endpoint}/${path}`, { method: "GET" });
          if (!back.ok) throw new Error(`R2 get ${back.status}`);
          const backBytes = await back.arrayBuffer();
          if (backBytes.byteLength !== bytes.length || hex(await crypto.subtle.digest("SHA-256", backBytes)) !== sha) {
            throw new Error("R2 copy does not match");
          }
          const { error: insErr } = await db.from("storage_migration").insert({
            old_url: t.old_url,
            kind: t.kind,
            school_id: t.school_id,
            bucket: t.bucket,
            object_name: t.object_name,
            new_key: `r2:${path}`,
            size_bytes: bytes.length,
            sha256: sha,
          });
          if (insErr) throw new Error(`record: ${insErr.message}`);
          copied++;
        } catch (e) {
          failed.push({ url: t.old_url, why: (e as Error).message });
        }
      }
      return json({ copied, failed, batch: (todo ?? []).length });
    }

    // ------------------------------------------------------- public_view
    // For guests (no sign-in needed): a photo is shown only if a LISTED,
    // verified school uses it on its public profile or in a public post.
    if (action === "public_view" && req.method === "POST") {
      const body = await req.json().catch(() => ({}));
      const keys: string[] = Array.isArray(body?.keys)
        ? [...new Set((body.keys as unknown[]).map(String))].slice(0, MAX_KEYS)
        : [];
      const parsed = keys
        .map((k) => ({ k, m: KEY.exec(k) }))
        .filter((x) => x.m)
        .map((x) => ({ key: x.k, school: x.m![2].toLowerCase() }));
      const schools = [...new Set(parsed.map((p) => p.school))];
      const shown = new Set<string>();
      if (schools.length > 0) {
        const { data: dirs } = await db
          .from("school_directory")
          .select("school_id, logo_url, photos")
          .in("school_id", schools)
          .eq("listed", true);
        const publicSchools = new Set<string>();
        for (const d of dirs ?? []) {
          const { data: ok } = await db.rpc("school_is_public", { p_school_id: d.school_id });
          if (ok !== true) continue;
          publicSchools.add(String(d.school_id).toLowerCase());
          if (d.logo_url) shown.add(d.logo_url);
          for (const p of (d.photos ?? []) as string[]) shown.add(p);
        }
        if (publicSchools.size > 0) {
          // Approved public posts only (pending alumni posts stay hidden). A
          // key can be a full photo (media) or its collage preview (media_thumbs).
          const wanted = parsed.map((p) => p.key);
          const base = () =>
            db.from("posts")
              .select("media, media_thumbs")
              .in("school_id", [...publicSchools])
              .eq("visibility", "public")
              .eq("status", "approved")
              .is("deleted_at", null);
          const [a, b] = await Promise.all([
            base().overlaps("media", wanted),
            base().overlaps("media_thumbs", wanted),
          ]);
          for (const p of [...(a.data ?? []), ...(b.data ?? [])]) {
            for (const m of (p.media ?? []) as string[]) if (m.includes("/public_media/")) shown.add(m);
            for (const m of (p.media_thumbs ?? []) as string[]) if (m.includes("/public_media/")) shown.add(m);
          }
        }
      }
      const urls: Record<string, string> = {};
      for (const p of parsed) {
        if (!shown.has(p.key)) continue;
        urls[p.key] = await fileLink(p.key);
      }
      return json({ urls, expires_in: VIEW_SECONDS });
    }

    // Who is calling?
    const userClient = createClient(supaUrl, anon, {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    let uid: string;
    let email: string;
    if (action === "view") {
      // view is asked for on every screen of photos and only hands out
      // one-hour links, so the sign-in is checked from its signature here
      // instead of with a round trip to Auth.
      const { data: c, error: cErr } = await userClient.auth.getClaims(authHeader.slice(7));
      const sub = c?.claims?.sub;
      if (cErr || typeof sub !== "string" || !UUID.test(sub)) return json({ error: "Not signed in" }, 401);
      uid = sub;
      email = String(c!.claims.email ?? "").toLowerCase();
    } else {
      const { data: who, error: whoErr } = await userClient.auth.getUser();
      if (whoErr || !who.user) return json({ error: "Not signed in" }, 401);
      uid = who.user.id;
      email = (who.user.email ?? "").toLowerCase();
    }

    const [{ data: profile }, { data: owner }] = await Promise.all([
      db.from("profiles").select("role, school_id").eq("id", uid).maybeSingle(),
      db.from("super_admins").select("id").eq("id", uid).maybeSingle(),
    ]);
    const isOwner = !!owner;
    const role = String(profile?.role ?? "").trim().toLowerCase();
    const mySchool = (profile?.school_id ?? null) as string | null;
    const isStaff = STAFF_ROLES.includes(role) && !!mySchool;

    // Approved alumni (no profile row): their school, while its Social Space is on.
    let alumniSchool: string | null = null;
    if (!profile && !isOwner) {
      const { data: acc } = await db
        .from("alumni_accounts")
        .select("school_id")
        .eq("user_id", uid)
        .eq("status", "approved")
        .maybeSingle();
      if (acc?.school_id) {
        const { data: on } = await db.rpc("social_active", { p_school_id: acc.school_id });
        if (on === true) alumniSchool = String(acc.school_id).toLowerCase();
      }
    }

    // ------------------------------------------------------------ upload
    if (action === "upload" && req.method === "POST") {
      // New photos go to R2 only once Trideta switches it on (secret
      // PHOTO_R2_UPLOADS=on), after every phone runs an app that can show them.
      // Until then the app stores photos the old way, with the old rules.
      const kind = (url.searchParams.get("kind") ?? "") as Kind;
      // public_media (directory photos, post pictures) is new, so it can use R2 now.
      if (kind !== "public_media" && Deno.env.get("PHOTO_R2_UPLOADS") !== "on") {
        return json({ error: "R2_UPLOADS_OFF" }, 409);
      }
      const schoolId = url.searchParams.get("school_id") ?? "";
      if (!KINDS.includes(kind)) return json({ error: "Unknown photo type" }, 400);
      if (!UUID.test(schoolId)) return json({ error: "Invalid school" }, 400);

      const sameSchool = mySchool === schoolId;
      const isAdmin = role === "admin" && sameSchool;
      let allowed = isOwner;
      if (!allowed) {
        if (kind === "student_passports" || kind === "school_logos" || kind === "public_media") allowed = isAdmin;
        else allowed = isStaff && sameSchool; // admins add staff; staff change their own photo
      }
      // Approved alumni add photos to their own posts.
      if (!allowed && kind === "public_media" && alumniSchool === schoolId.toLowerCase()) allowed = true;
      if (!allowed) return json({ error: "Not allowed" }, 403);

      const declared = Number(req.headers.get("content-length") ?? 0);
      if (declared > MAX_BYTES) return json({ error: "The photo is too large" }, 413);
      const buf = new Uint8Array(await req.arrayBuffer());
      if (buf.length === 0 || buf.length > MAX_BYTES) return json({ error: "The photo is too large" }, 413);

      const isJpeg = buf[0] === 0xff && buf[1] === 0xd8 && buf[2] === 0xff;
      const isPng = buf[0] === 0x89 && buf[1] === 0x50 && buf[2] === 0x4e && buf[3] === 0x47;
      if (!isJpeg && !isPng) return json({ error: "Only JPEG or PNG photos are accepted" }, 415);

      const ext = isPng ? "png" : "jpg";
      const path = `photos/${kind}/${schoolId}/${crypto.randomUUID()}.${ext}`;
      const put = await aws.fetch(`${endpoint}/${path}`, {
        method: "PUT",
        headers: {
          "Content-Type": isPng ? "image/png" : "image/jpeg",
          // A key is never reused, so the photo behind it never changes.
          "Cache-Control": "private, max-age=31536000, immutable",
        },
        body: buf,
      });
      if (!put.ok) {
        console.error("R2 put failed", put.status, await put.text());
        return json({ error: "Upload failed" }, 502);
      }
      return json({ key: `r2:${path}`, size: buf.length });
    }

    // -------------------------------------------------------------- view
    if (action === "view" && req.method === "POST") {
      const body = await req.json().catch(() => ({}));
      const keys: string[] = Array.isArray(body?.keys)
        ? [...new Set((body.keys as unknown[]).map(String))].slice(0, MAX_KEYS)
        : [];
      const parsed = keys
        .map((k) => ({ k, m: KEY.exec(k) }))
        .filter((x) => x.m)
        .map((x) => ({ key: x.k, kind: x.m![1] as Kind, school: x.m![2].toLowerCase() }));

      const staffHere = (p: { school: string }) => isStaff && mySchool!.toLowerCase() === p.school;

      // Parents: which schools and which student photos are theirs? Not
      // needed when every photo asked for is already the caller's own school's.
      let parentSchools = new Set<string>();
      let ownStudentKeys = new Set<string>();
      if (!isOwner && email && parsed.some((p) => !staffHere(p))) {
        const studentKeys = parsed.filter((p) => p.kind === "student_passports").map((p) => p.key);
        const { data: kids } = await db
          .from("students")
          .select("school_id, passport_url")
          .ilike("parent_email", email.replace(/[\\%_]/g, (c) => "\\" + c)); // exact match, any case
        for (const k of kids ?? []) {
          if (k.school_id) parentSchools.add(String(k.school_id).toLowerCase());
          if (k.passport_url && studentKeys.includes(k.passport_url)) ownStudentKeys.add(k.passport_url);
        }
      }

      const allowed = parsed.filter((p) => {
        const ok = isOwner ||
          staffHere(p) ||
          (p.kind === "student_passports" ? ownStudentKeys.has(p.key) : parentSchools.has(p.school));
        const alumniOk = alumniSchool === p.school && (p.kind === "public_media" || p.kind === "school_logos");
        return ok || alumniOk;
      });
      const urls: Record<string, string> = {};
      await Promise.all(allowed.map(async (p) => {
        urls[p.key] = await fileLink(p.key);
      }));
      return json({ urls, expires_in: VIEW_SECONDS });
    }

    return json({ error: "Unknown action" }, 400);
  } catch (e) {
    console.error(e);
    return json({ error: "Something went wrong" }, 500);
  }
});

// What kind of picture the bytes really are (by their first bytes, not the
// file name). Null when it is not a picture.
function sniffImage(b: Uint8Array): { ext: string; type: string } | null {
  if (b.length < 12) return null;
  const ascii = (from: number, to: number) => String.fromCharCode(...b.slice(from, to));
  if (b[0] === 0xff && b[1] === 0xd8) return { ext: "jpg", type: "image/jpeg" };
  if (b[0] === 0x89 && ascii(1, 4) === "PNG") return { ext: "png", type: "image/png" };
  if (ascii(0, 4) === "RIFF" && ascii(8, 12) === "WEBP") return { ext: "webp", type: "image/webp" };
  if (ascii(0, 4) === "GIF8") return { ext: "gif", type: "image/gif" };
  if (b[0] === 0x42 && b[1] === 0x4d) return { ext: "bmp", type: "image/bmp" };
  if (ascii(4, 8) === "ftyp") {
    const brand = ascii(8, 12);
    if (brand.startsWith("avi")) return { ext: "avif", type: "image/avif" };
    if (["heic", "heix", "hevc", "heim", "heis", "mif1", "msf1"].includes(brand)) {
      return { ext: "heic", type: "image/heic" };
    }
  }
  return null;
}

// ------------------------------------------------------------ file links
const enc = new TextEncoder();

async function fileSig(msg: string): Promise<string> {
  // Keyed with a server-only secret, so only this function can make links.
  const k = await crypto.subtle.importKey(
    "raw",
    enc.encode("trideta-photo-file:" + Deno.env.get("R2_SECRET_ACCESS_KEY")),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = new Uint8Array(await crypto.subtle.sign("HMAC", k, enc.encode(msg)));
  return btoa(String.fromCharCode(...sig)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function publicBase(): string {
  const raw = Deno.env.get("SUPABASE_URL") ?? "";
  try {
    const h = new URL(raw);
    if (h.hostname.endsWith(".supabase.co")) return h.origin;
  } catch (_) { /* fall through */ }
  return "https://tkuupmyrodazfrrembsc.supabase.co";
}

/** A short-lived link that opens [key] through this function. */
async function fileLink(key: string): Promise<string> {
  const exp = Math.floor(Date.now() / 1000) + VIEW_SECONDS;
  const sig = await fileSig(`${key}|${exp}`);
  return `${publicBase()}/functions/v1/photo-storage?action=file&k=${encodeURIComponent(key)}&e=${exp}&s=${sig}`;
}

async function serveFile(u: URL): Promise<Response> {
  const key = u.searchParams.get("k") ?? "";
  const exp = Number(u.searchParams.get("e") ?? 0);
  const sig = u.searchParams.get("s") ?? "";
  if (!KEY.test(key) || !Number.isFinite(exp)) return new Response("Bad link", { status: 400 });
  if (exp < Math.floor(Date.now() / 1000)) return new Response("Link expired", { status: 403 });
  const want = await fileSig(`${key}|${exp}`);
  let diff = want.length ^ sig.length;
  for (let i = 0; i < Math.min(want.length, sig.length); i++) diff |= want.charCodeAt(i) ^ sig.charCodeAt(i);
  if (diff !== 0) return new Response("Bad link", { status: 403 });

  const account = Deno.env.get("R2_ACCOUNT_ID");
  const accessKeyId = Deno.env.get("R2_ACCESS_KEY_ID");
  const secretAccessKey = Deno.env.get("R2_SECRET_ACCESS_KEY");
  const bucket = Deno.env.get("R2_BUCKET");
  if (!account || !accessKeyId || !secretAccessKey || !bucket) return new Response("Not configured", { status: 503 });
  const aws = new AwsClient({ accessKeyId, secretAccessKey, service: "s3", region: "auto" });
  const r = await aws.fetch(`https://${account}.r2.cloudflarestorage.com/${bucket}/${key.substring(3)}`, { method: "GET" });
  if (!r.ok) return new Response("Not found", { status: r.status === 404 ? 404 : 502 });
  const headers = new Headers({
    "Content-Type": r.headers.get("Content-Type") ?? "application/octet-stream",
    "Cache-Control": "private, max-age=3600",
    "Access-Control-Allow-Origin": "*",
  });
  const len = r.headers.get("Content-Length");
  if (len) headers.set("Content-Length", len);
  return new Response(r.body, { status: 200, headers });
}
