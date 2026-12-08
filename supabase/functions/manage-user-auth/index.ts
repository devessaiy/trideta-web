// Deletes a login (auth account).
// SECURITY: the caller must be signed in. A person may delete their own account. An admin may delete
// staff of their OWN school, and parents who have no children in any other school and no remaining
// (not deleted) child in their own school (including accounts left over after a student or school was
// removed). Nobody else can delete anything.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

function reply(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

async function getCaller(req: Request) {
  const authHeader = req.headers.get("Authorization") ?? "";
  if (!authHeader.startsWith("Bearer ")) return null;
  const url = Deno.env.get("SUPABASE_URL") ?? "";
  const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const userClient = createClient(url, anon, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data, error } = await userClient.auth.getUser();
  if (error || !data.user) return null;
  const admin = createClient(url, service, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: profile } = await admin.from("profiles").select("role, school_id").eq("id", data.user.id).maybeSingle();
  const { data: owner } = await admin.from("super_admins").select("id").eq("id", data.user.id).maybeSingle();
  return {
    admin,
    id: data.user.id,
    email: (data.user.email ?? "").toLowerCase(),
    role: String(profile?.role ?? "").trim().toLowerCase(),
    schoolId: (profile?.school_id ?? null) as string | null,
    isOwner: !!owner,
  };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });

  try {
    const caller = await getCaller(req);
    if (!caller) return reply({ error: "Please sign in again." }, 401);

    const { action, email } = await req.json();
    if (action !== "delete") return reply({ error: "Invalid action" }, 400);
    if (typeof email !== "string" || !email.includes("@")) return reply({ error: "Invalid email" }, 400);

    const target = email.trim().toLowerCase();
    const admin = caller.admin;
    const isSelf = target === caller.email;

    if (!isSelf && !caller.isOwner && !(caller.role === "admin" && caller.schoolId)) {
      return reply({ error: "You are not allowed to delete this account." }, 403);
    }

    const { data: userId } = await admin.rpc("get_user_id_by_email", { user_email: target });
    if (!userId) {
      return reply({ success: true, message: "User not found in Auth. (Skipped)" }, 200);
    }

    if (!isSelf && !caller.isOwner) {
      const { data: prof } = await admin.from("profiles").select("role, school_id").eq("id", userId).maybeSingle();
      const targetRole = String(prof?.role ?? "").trim().toLowerCase();
      let allowed = false;
      if (prof && ["teacher", "bursar", "principal"].includes(targetRole) && prof.school_id === caller.schoolId) {
        allowed = true; // staff of the admin's own school
      } else if (!prof || targetRole === "parent") {
        // a parent (or a leftover login) with no children in any other school
        const { data: summary } = await admin.rpc("parent_children_summary", {
          p_email: target,
          p_school: caller.schoolId,
        });
        allowed = !!summary && summary.elsewhere === false;
        if (allowed) {
          // ...and no other child (not deleted) in this school either: a
          // sibling still needs this login.
          const { data: kids, error: kidsError } = await admin
            .from("students").select("id")
            .ilike("parent_email", target)
            .is("deleted_at", null)
            .limit(1);
          if (kidsError || (kids && kids.length > 0)) allowed = false;
        }
      }
      if (!allowed) return reply({ error: "You are not allowed to delete this account." }, 403);
    }

    const { error: deleteError } = await admin.auth.admin.deleteUser(userId as string);
    if (deleteError) throw deleteError;
    return reply({ success: true, message: "User deleted from Auth" }, 200);
  } catch (error) {
    return reply({ error: (error as Error).message ?? "Something went wrong" }, 400);
  }
});
