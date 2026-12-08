// Trideta document storage on Cloudflare R2.
// - upload: the app sends the PDF here; we check who the user is, what they may upload,
//   the size and that it really is a PDF, then store it privately in R2.
// - download: we check (through the database's own access rules) that the user may see the
//   document, then return a private link that works for 2 minutes.
// The R2 keys live only here, as secrets. They are never in the app.
import { AwsClient } from "npm:aws4fetch@1.0.20";

const MAX_BYTES: Record<string, number> = {
  curriculum_docs: 5 * 1024 * 1024,
  lesson_notes: 2 * 1024 * 1024,
};
// The folder comes FIRST in the path so storage rules can expire a whole folder.
const FOLDER: Record<string, string> = {
  curriculum_docs: "curriculum",
  lesson_notes: "lesson-notes",
};
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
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
    if (!authHeader.startsWith("Bearer ")) {
      return json({ error: "Not signed in" }, 401);
    }

    const supaUrl = Deno.env.get("SUPABASE_URL")!;
    const anon = Deno.env.get("SUPABASE_ANON_KEY")!;
    const account = Deno.env.get("R2_ACCOUNT_ID");
    const accessKeyId = Deno.env.get("R2_ACCESS_KEY_ID");
    const secretAccessKey = Deno.env.get("R2_SECRET_ACCESS_KEY");
    const bucket = Deno.env.get("R2_BUCKET");
    if (!account || !accessKeyId || !secretAccessKey || !bucket) {
      return json({ error: "STORAGE_NOT_CONFIGURED" }, 503);
    }

    const aws = new AwsClient({
      accessKeyId,
      secretAccessKey,
      service: "s3",
      region: "auto",
    });
    const endpoint = `https://${account}.r2.cloudflarestorage.com/${bucket}`;

    // Ask the database a yes/no question as the signed-in user.
    const rpc = async (name: string, args: Record<string, unknown>) => {
      const r = await fetch(`${supaUrl}/rest/v1/rpc/${name}`, {
        method: "POST",
        headers: {
          apikey: anon,
          Authorization: authHeader,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(args),
      });
      if (!r.ok) throw new Error(`rpc ${name} failed: ${r.status}`);
      return await r.json();
    };

    const url = new URL(req.url);
    const action = url.searchParams.get("action");

    // ------------------------------------------------------------ upload
    if (action === "upload" && req.method === "POST") {
      const table = url.searchParams.get("table") ?? "";
      const docId = url.searchParams.get("doc_id") ?? "";
      const schoolId = url.searchParams.get("school_id") ?? "";
      const className = url.searchParams.get("class_name") ?? "";
      const subjectName = url.searchParams.get("subject_name") ?? "";

      if (!MAX_BYTES[table]) return json({ error: "Unknown document type" }, 400);
      if (!UUID.test(docId) || !UUID.test(schoolId)) {
        return json({ error: "Invalid id" }, 400);
      }

      let allowed = false;
      if (table === "curriculum_docs") {
        allowed = (await rpc("check_is_tenant_admin", {
          target_school_id: schoolId,
        })) === true;
      } else {
        if (!className || !subjectName) {
          return json({ error: "Class and subject are required" }, 400);
        }
        allowed = (await rpc("teacher_has_assignment", {
          p_school_id: schoolId,
          p_class: className,
          p_subject: subjectName,
        })) === true;
      }
      if (!allowed) return json({ error: "Not allowed" }, 403);
      if ((await rpc("school_can_write", { target_school_id: schoolId })) !== true) {
        return json({ error: "This school's subscription is not active" }, 403);
      }

      const declared = Number(req.headers.get("content-length") ?? 0);
      if (!declared || declared > MAX_BYTES[table]) {
        return json({ error: "The file is too large" }, 413);
      }
      const buf = new Uint8Array(await req.arrayBuffer());
      if (buf.length === 0 || buf.length > MAX_BYTES[table]) {
        return json({ error: "The file is too large" }, 413);
      }
      // A real PDF starts with %PDF
      if (!(buf[0] === 0x25 && buf[1] === 0x50 && buf[2] === 0x44 && buf[3] === 0x46)) {
        return json({ error: "Only PDF files are accepted" }, 415);
      }

      const key = `${FOLDER[table]}/${schoolId}/${docId}.pdf`;
      const put = await aws.fetch(`${endpoint}/${key}`, {
        method: "PUT",
        headers: { "Content-Type": "application/pdf" },
        body: buf,
      });
      if (!put.ok) {
        console.error("R2 put failed", put.status, await put.text());
        return json({ error: "Upload failed" }, 502);
      }
      return json({ file_key: key, file_size: buf.length });
    }

    // ---------------------------------------------------------- download
    if (action === "download" && req.method === "POST") {
      const { table, id } = await req.json();
      if (!MAX_BYTES[table] || !UUID.test(String(id))) {
        return json({ error: "Invalid request" }, 400);
      }
      // The database decides: if the user may not see this row, nothing comes back.
      const q = await fetch(
        `${supaUrl}/rest/v1/${table}?id=eq.${id}&select=file_key`,
        { headers: { apikey: anon, Authorization: authHeader } },
      );
      if (!q.ok) return json({ error: "Not found" }, 404);
      const rows = await q.json();
      if (!Array.isArray(rows) || rows.length === 0) {
        return json({ error: "Not found" }, 404);
      }
      const signed = await aws.sign(
        `${endpoint}/${rows[0].file_key}?X-Amz-Expires=120`,
        { method: "GET", aws: { signQuery: true } },
      );
      return json({ url: signed.url, expires_in: 120 });
    }

    return json({ error: "Unknown action" }, 400);
  } catch (e) {
    console.error(e);
    return json({ error: "Something went wrong" }, 500);
  }
});
