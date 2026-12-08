// Trideta shared notification sender.
// It only drains a queue (public.notification_outbox) that the database fills.
// Callers cannot send arbitrary messages through it, so it is safe to be reachable.
// It reuses the existing Firebase service account secret and the same device tokens
// (profiles.fcm_tokens) as the older send-push-notifications function.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { JWT } from "npm:google-auth-library@9";

const BATCH = 50;
const MAX_ROUNDS = 4;
const MAX_ATTEMPTS = 3;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

type Row = {
  id: string;
  user_id: string;
  title: string;
  body: string;
  data: Record<string, unknown> | null;
  attempts: number;
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });

  try {
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL") ?? "",
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    );

    const saStr = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
    if (!saStr) return json({ error: "FIREBASE_NOT_CONFIGURED" }, 503);
    const sa = JSON.parse(saStr);
    const fcmUrl =
      `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;

    let accessToken: string | null = null;
    const getAccessToken = async () => {
      if (accessToken) return accessToken;
      const jwt = new JWT({
        email: sa.client_email,
        key: sa.private_key,
        scopes: ["https://www.googleapis.com/auth/firebase.messaging"],
      });
      const t = await jwt.authorize();
      accessToken = t.access_token ?? null;
      if (!accessToken) throw new Error("No Firebase access token");
      return accessToken;
    };

    const totals = { claimed: 0, sent: 0, no_device: 0, retry: 0, failed: 0, tokens_removed: 0 };

    for (let round = 0; round < MAX_ROUNDS; round++) {
      const { data: claimed, error: claimError } = await supabase.rpc(
        "claim_notifications",
        { p_limit: BATCH },
      );
      if (claimError) throw new Error(`claim failed: ${claimError.message}`);
      const rows = (claimed ?? []) as Row[];
      if (rows.length === 0) break;
      totals.claimed += rows.length;

      const userIds = [...new Set(rows.map((r) => r.user_id))];
      const { data: profiles, error: profError } = await supabase
        .from("profiles")
        .select("id, fcm_tokens")
        .in("id", userIds);
      if (profError) throw new Error(`profiles failed: ${profError.message}`);
      const tokensByUser = new Map<string, string[]>();
      for (const p of profiles ?? []) {
        tokensByUser.set(p.id, Array.isArray(p.fcm_tokens) ? p.fcm_tokens : []);
      }

      const bearer = await getAccessToken();

      for (const row of rows) {
        const tokens = [...new Set(tokensByUser.get(row.user_id) ?? [])];
        if (tokens.length === 0) {
          await supabase.from("notification_outbox")
            .update({ status: "no_device" }).eq("id", row.id);
          totals.no_device++;
          continue;
        }

        // FCM data values must be strings.
        const data: Record<string, string> = { click_action: "FLUTTER_NOTIFICATION_CLICK" };
        for (const [k, v] of Object.entries(row.data ?? {})) data[k] = String(v);

        const results = await Promise.all(tokens.map(async (token) => {
          try {
            const res = await fetch(fcmUrl, {
              method: "POST",
              headers: {
                "Content-Type": "application/json",
                Authorization: `Bearer ${bearer}`,
              },
              body: JSON.stringify({
                message: {
                  token,
                  notification: { title: row.title, body: row.body },
                  data,
                },
              }),
            });
            if (res.ok) return { token, ok: true, dead: false, error: "" };
            const text = await res.text();
            const dead = res.status === 404 || text.includes("UNREGISTERED");
            return { token, ok: false, dead, error: `${res.status}` };
          } catch (e) {
            return { token, ok: false, dead: false, error: String((e as Error).message) };
          }
        }));

        const delivered = results.filter((r) => r.ok).length;
        const dead = results.filter((r) => r.dead).map((r) => r.token);
        const transient = results.find((r) => !r.ok && !r.dead);

        if (dead.length > 0) {
          const keep = (tokensByUser.get(row.user_id) ?? []).filter((t) => !dead.includes(t));
          await supabase.from("profiles").update({ fcm_tokens: keep }).eq("id", row.user_id);
          totals.tokens_removed += dead.length;
        }

        if (delivered > 0) {
          await supabase.from("notification_outbox")
            .update({ status: "sent", sent_at: new Date().toISOString(), last_error: null })
            .eq("id", row.id);
          totals.sent++;
        } else if (transient) {
          const giveUp = row.attempts >= MAX_ATTEMPTS;
          await supabase.from("notification_outbox")
            .update({ status: giveUp ? "failed" : "pending", last_error: transient.error })
            .eq("id", row.id);
          if (giveUp) totals.failed++; else totals.retry++;
        } else {
          // every token was dead and has been removed
          await supabase.from("notification_outbox")
            .update({ status: "no_device" }).eq("id", row.id);
          totals.no_device++;
        }
      }

      if (rows.length < BATCH) break;
    }

    return json({ success: true, ...totals });
  } catch (e) {
    console.error("notify-users error:", e);
    return json({ error: String((e as Error).message ?? e) }, 500);
  }
});
