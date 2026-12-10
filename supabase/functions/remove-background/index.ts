// Passport photo background removal (remove.bg) for student and staff photos.
// The remove.bg API key lives only here, as the Supabase secret
// REMOVE_BG_API_KEY. It is never in the app or the repo.
//
// POST raw image bytes (JPEG or PNG, up to 4 MB) with the user's session.
// Only signed-in school staff (or Trideta super admins) may use it.
// Returns the cut-out PNG as application/octet-stream.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const MAX_BYTES = 4 * 1024 * 1024;
const STAFF_ROLES = ["admin", "principal", "teacher", "bursar", "finance", "proprietor", "owner"];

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
  if (req.method !== "POST") return json({ error: "Use POST" }, 405);

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) return json({ error: "Not signed in" }, 401);

    const apiKey = Deno.env.get("REMOVE_BG_API_KEY");
    if (!apiKey) return json({ error: "BACKGROUND_REMOVAL_NOT_CONFIGURED" }, 503);

    const supaUrl = Deno.env.get("SUPABASE_URL")!;
    const anon = Deno.env.get("SUPABASE_ANON_KEY")!;
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

    // Who is calling?
    const uc = createClient(supaUrl, anon, {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: who } = await uc.auth.getUser();
    const uid = who?.user?.id;
    if (!uid) return json({ error: "Not signed in" }, 401);

    // School staff or a Trideta super admin only (parents and guests can't).
    const db = createClient(supaUrl, service, { auth: { persistSession: false, autoRefreshToken: false } });
    const [{ data: prof }, { data: sa }] = await Promise.all([
      db.from("profiles").select("role").eq("id", uid).maybeSingle(),
      db.from("super_admins").select("id").eq("id", uid).maybeSingle(),
    ]);
    const role = String(prof?.role ?? "").toLowerCase();
    if (!sa && !STAFF_ROLES.includes(role)) return json({ error: "Not allowed" }, 403);

    // The photo: a real JPEG or PNG, not too big.
    const bytes = new Uint8Array(await req.arrayBuffer());
    if (bytes.length === 0) return json({ error: "No image" }, 400);
    if (bytes.length > MAX_BYTES) return json({ error: "Image too large" }, 413);
    const isJpeg = bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff;
    const isPng = bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47;
    if (!isJpeg && !isPng) return json({ error: "Only JPEG or PNG photos" }, 415);

    const form = new FormData();
    form.append("image_file", new Blob([bytes], { type: isPng ? "image/png" : "image/jpeg" }), isPng ? "upload.png" : "upload.jpg");
    form.append("size", "auto");

    const rb = await fetch("https://api.remove.bg/v1.0/removebg", {
      method: "POST",
      headers: { "X-Api-Key": apiKey },
      body: form,
    });
    if (!rb.ok) {
      // 402 = out of credits, 429 = rate limited; the app keeps the original photo.
      return json({ error: `remove.bg ${rb.status}` }, rb.status === 402 || rb.status === 429 ? rb.status : 502);
    }

    return new Response(await rb.arrayBuffer(), {
      status: 200,
      headers: { ...cors, "Content-Type": "application/octet-stream" },
    });
  } catch (e) {
    return json({ error: String((e as Error)?.message ?? e) }, 500);
  }
});
