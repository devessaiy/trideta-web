// migrate-parent-email  (STEP 1: caller gate + "parents only" guard + school scope)
// SECURITY: caller must be a signed-in school admin or the Trideta owner, and
// neither account involved may be staff or the owner (so this can never rename
// or delete an admin/teacher/bursar/owner login).
import { createClient } from "https://esm.sh/@supabase/supabase-js@2"

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
}
const reply = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } })

async function getCaller(req: Request) {
  const authHeader = req.headers.get('Authorization') ?? ''
  if (!authHeader.startsWith('Bearer ')) return null
  const url = Deno.env.get('SUPABASE_URL') ?? ''
  const anon = Deno.env.get('SUPABASE_ANON_KEY') ?? ''
  const service = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''
  const userClient = createClient(url, anon, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false, autoRefreshToken: false },
  })
  const { data, error } = await userClient.auth.getUser()
  if (error || !data.user) return null
  const admin = createClient(url, service, { auth: { persistSession: false, autoRefreshToken: false } })
  const { data: profile } = await admin.from('profiles').select('role, school_id').eq('id', data.user.id).maybeSingle()
  const { data: owner } = await admin.from('super_admins').select('id').eq('id', data.user.id).maybeSingle()
  return {
    admin,
    id: data.user.id,
    role: String(profile?.role ?? '').trim().toLowerCase(),
    schoolId: (profile?.school_id ?? null) as string | null,
    isOwner: !!owner,
  }
}

// true when the auth user is safe to touch: a parent, or an account with no profile yet
async function isParentOrProfileless(admin: any, userId: string) {
  const { data: owner } = await admin.from('super_admins').select('id').eq('id', userId).maybeSingle()
  if (owner) return false
  const { data: profile } = await admin.from('profiles').select('role').eq('id', userId).maybeSingle()
  if (!profile) return true
  return String(profile.role ?? '').trim().toLowerCase() === 'parent'
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })

  try {
    // 🔒 STEP 1 GATE (same 200 + {error} shape the app already reads)
    const caller = await getCaller(req)
    if (!caller) return reply({ error: 'Please sign in again.' })
    const isSchoolAdmin = caller.role === 'admin' && !!caller.schoolId
    if (!(isSchoolAdmin || caller.isOwner)) {
      return reply({ error: 'You are not allowed to migrate parent accounts.' })
    }

    const supabaseAdmin = caller.admin
    const body = await req.json().catch(() => ({}));
    const oldEmail = body.oldEmail?.toLowerCase().trim();
    const newEmail = body.newEmail?.toLowerCase().trim();

    if (!oldEmail || !newEmail) {
      return reply({ error: "Missing email data for migration." })
    }

    const { data: oldUserId, error: rpcError1 } = await supabaseAdmin.rpc('get_user_id_by_email', { user_email: oldEmail });
    const { data: newUserId, error: rpcError2 } = await supabaseAdmin.rpc('get_user_id_by_email', { user_email: newEmail });
    if (rpcError1 || rpcError2) {
      return reply({ error: `RPC Search Error: ${rpcError1?.message || rpcError2?.message}` })
    }

    // 🔒 never touch staff / owner logins
    if (oldUserId && !(await isParentOrProfileless(supabaseAdmin, oldUserId))) {
      return reply({ error: "This email belongs to a school staff account and cannot be migrated." })
    }
    if (newUserId && !(await isParentOrProfileless(supabaseAdmin, newUserId))) {
      return reply({ error: "The new login belongs to a school staff account and cannot be used." })
    }

    // 🔒 scope: the old login must belong to a parent with a child in the caller's own school
    // (the admission screen only ever finds siblings in the admin's own school, so the
    // legitimate flow always satisfies this). The owner is exempt.
    if (!caller.isOwner) {
      const exactOld = oldEmail.replace(/[\\%_]/g, (c: string) => '\\' + c)
      const { data: kids } = await supabaseAdmin
        .from('students').select('id')
        .eq('school_id', caller.schoolId).ilike('parent_email', exactOld).limit(1)
      if (!kids || kids.length === 0) {
        return reply({ error: "This parent has no child in your school, so you cannot migrate this account." })
      }
    }

    // 2. MIGRATE AUTH ACCOUNT (unchanged)
    if (newUserId) {
      if (oldUserId && oldUserId !== newUserId) {
        await supabaseAdmin.auth.admin.deleteUser(oldUserId);
      }
    } else if (oldUserId) {
      const { error: updateError } = await supabaseAdmin.auth.admin.updateUserById(
        oldUserId, { email: newEmail, email_confirm: true }
      );
      if (updateError) {
        if (updateError.message.toLowerCase().includes("already been registered")) {
          await supabaseAdmin.auth.admin.deleteUser(oldUserId);
        } else {
          return reply({ error: `Auth Update Failed: ${updateError.message}` })
        }
      }
    }

    // 3. UPDATE THE DATABASE (unchanged)
    const { error: dbError } = await supabaseAdmin
      .from('students').update({ parent_email: newEmail }).eq('parent_email', oldEmail);
    if (dbError) {
      return reply({ error: `Database Sync Failed: ${dbError.message}` })
    }

    return reply({ success: true })
  } catch (error: any) {
    return reply({ error: `Server Crash: ${error.message}` })
  }
})
