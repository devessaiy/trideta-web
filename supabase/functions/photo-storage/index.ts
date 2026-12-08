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

const KINDS = ["student_passports", "staff_passports", "school_logos"] as const;
type Kind = typeof KINDS[number];
const MAX_BYTES = 512 * 1024;
const VIEW_SECONDS = 3600;
const MAX_KEYS = 100;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
// r2:photos/<kind>/<school_id>/<uuid>.<jpg|png>
const KEY = /^r2:photos\/(student_passports|staff_passports|school_logos)\/([0-9a-f-]{36})\/([0-9a-f-]{36})\.(jpg|png)$/i;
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

    // Who is calling?
    const userClient = createClient(supaUrl, anon, {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: who, error: whoErr } = await userClient.auth.getUser();
    if (whoErr || !who.user) return json({ error: "Not signed in" }, 401);
    const uid = who.user.id;
    const email = (who.user.email ?? "").toLowerCase();

    const db = createClient(supaUrl, service, { auth: { persistSession: false, autoRefreshToken: false } });
    const [{ data: profile }, { data: owner }] = await Promise.all([
      db.from("profiles").select("role, school_id").eq("id", uid).maybeSingle(),
      db.from("super_admins").select("id").eq("id", uid).maybeSingle(),
    ]);
    const isOwner = !!owner;
    const role = String(profile?.role ?? "").trim().toLowerCase();
    const mySchool = (profile?.school_id ?? null) as string | null;
    const isStaff = STAFF_ROLES.includes(role) && !!mySchool;

    const url = new URL(req.url);
    const action = url.searchParams.get("action");

    // ------------------------------------------------------------ upload
    if (action === "upload" && req.method === "POST") {
      // New photos go to R2 only once Trideta switches it on (secret
      // PHOTO_R2_UPLOADS=on), after every phone runs an app that can show them.
      // Until then the app stores photos the old way, with the old rules.
      if (Deno.env.get("PHOTO_R2_UPLOADS") !== "on") {
        return json({ error: "R2_UPLOADS_OFF" }, 409);
      }
      const kind = (url.searchParams.get("kind") ?? "") as Kind;
      const schoolId = url.searchParams.get("school_id") ?? "";
      if (!KINDS.includes(kind)) return json({ error: "Unknown photo type" }, 400);
      if (!UUID.test(schoolId)) return json({ error: "Invalid school" }, 400);

      const sameSchool = mySchool === schoolId;
      const isAdmin = role === "admin" && sameSchool;
      let allowed = isOwner;
      if (!allowed) {
        if (kind === "student_passports" || kind === "school_logos") allowed = isAdmin;
        else allowed = isStaff && sameSchool; // admins add staff; staff change their own photo
      }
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

      // Parents: which schools and which student photos are theirs?
      let parentSchools = new Set<string>();
      let ownStudentKeys = new Set<string>();
      if (!isOwner && email) {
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

      const urls: Record<string, string> = {};
      for (const p of parsed) {
        const staffHere = isStaff && mySchool!.toLowerCase() === p.school;
        const ok = isOwner ||
          staffHere ||
          (p.kind === "student_passports" ? ownStudentKeys.has(p.key) : parentSchools.has(p.school));
        if (!ok) continue;
        const signed = await aws.sign(
          `${endpoint}/${p.key.substring(3)}?X-Amz-Expires=${VIEW_SECONDS}`,
          { method: "GET", aws: { signQuery: true } },
        );
        urls[p.key] = signed.url;
      }
      return json({ urls, expires_in: VIEW_SECONDS });
    }

    return json({ error: "Unknown action" }, 400);
  } catch (e) {
    console.error(e);
    return json({ error: "Something went wrong" }, 500);
  }
});
