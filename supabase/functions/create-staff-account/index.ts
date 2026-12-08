// Creates a staff account (teacher or bursar) for a school.
// SECURITY: the caller must be signed in, and must be the admin of that same school
// (or the Trideta owner). Nobody else can create accounts.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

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

    const { email, password, first_name, last_name, school_id, role, phone, designation, passport_url } = await req.json();

    if (!UUID.test(String(school_id ?? ""))) return reply({ error: "Invalid school." }, 400);
    if (typeof email !== "string" || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      return reply({ error: "Invalid email address." }, 400);
    }
    if (typeof password !== "string" || password.length < 6) {
      return reply({ error: "The password must be at least 6 characters." }, 400);
    }

    const wantedRole = String(role ?? "").trim().toLowerCase();
    const adminOfThisSchool = caller.role === "admin" && caller.schoolId === school_id;
    if (!(adminOfThisSchool || caller.isOwner)) {
      return reply({ error: "You are not allowed to add staff to this school." }, 403);
    }
    const allowedRoles = caller.isOwner ? ["teacher", "bursar", "admin", "principal"] : ["teacher", "bursar"];
    if (!allowedRoles.includes(wantedRole)) {
      return reply({ error: "That role cannot be created here." }, 403);
    }
    // A school waiting for Trideta's verification cannot add staff yet.
    if (!caller.isOwner) {
      const { data: verified } = await caller.admin.rpc("school_is_verified", { p_school_id: school_id });
      if (verified !== true) {
        return reply({ error: "Your school is waiting for Trideta to verify it. You can add staff once it is approved." }, 403);
      }
    }

    const supabaseAdmin = caller.admin;

    const { data: user, error: userError } = await supabaseAdmin.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      user_metadata: { first_name, last_name, school_id, role },
    });
    if (userError) throw userError;

    const fullName = `${first_name ?? ""} ${last_name ?? ""}`.trim();
    const { error: profileError } = await supabaseAdmin.from("profiles").insert({
      id: user.user.id,
      role,
      email,
      full_name: fullName,
      school_id,
      phone_number: phone,
      designation: designation || "Educator",
      passport_url: passport_url || null,
    });
    if (profileError) {
      // Do not leave a login without a profile behind.
      await supabaseAdmin.auth.admin.deleteUser(user.user.id);
      throw profileError;
    }

    return reply({ user_id: user.user.id, message: "Staff account created successfully" }, 200);
  } catch (error) {
    return reply({ error: (error as Error).message ?? "Something went wrong" }, 400);
  }
});
