// reset-parent-password  (STEP 1: caller gate + scope guard)
// SECURITY: caller must be a signed-in school admin (or the Trideta owner).
// An admin may only reset a PARENT account that has a child in THEIR school.
// Staff, admin and owner logins can never be reset through this function.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2"

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
}
const reply = (body: unknown) =>
  new Response(JSON.stringify(body), { status: 200, headers: { ...corsHeaders, 'Content-Type': 'application/json' } })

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

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })

  try {
    // 🔒 STEP 1 GATE
    const caller = await getCaller(req)
    if (!caller) return reply({ error: 'Please sign in again.' })
    const isSchoolAdmin = caller.role === 'admin' && !!caller.schoolId
    if (!(isSchoolAdmin || caller.isOwner)) {
      return reply({ error: 'You are not allowed to reset passwords.' })
    }

    const supabaseAdmin = caller.admin
    let body;
    try { body = await req.json(); } catch (_) { return reply({ error: "Invalid request payload." }) }

    const email = body.email?.toLowerCase().trim();
    const newPassword = body.newPassword;
    if (!email || !newPassword) return reply({ error: "Email and new password are required." })
    if (typeof newPassword !== 'string' || newPassword.length < 6) {
      return reply({ error: "The password must be at least 6 characters." })
    }

    const { data: userId, error: rpcError } = await supabaseAdmin.rpc('get_user_id_by_email', { user_email: email });
    if (rpcError) return reply({ error: `RPC Search Error: ${rpcError.message}` })
    if (!userId) return reply({ error: "Parent account not found in Auth system." })

    // 🔒 target must be a plain parent account
    const { data: targetOwner } = await supabaseAdmin.from('super_admins').select('id').eq('id', userId).maybeSingle()
    const { data: targetProfile } = await supabaseAdmin.from('profiles').select('role').eq('id', userId).maybeSingle()
    const targetRole = String(targetProfile?.role ?? '').trim().toLowerCase()
    if (targetOwner || (targetProfile && targetRole !== 'parent')) {
      return reply({ error: "This is not a parent account. Staff passwords are managed separately." })
    }

    // 🔒 scope: the parent must have a child in the caller's own school (owner is exempt)
    if (!caller.isOwner) {
      // escape LIKE wildcards so an email containing _ or % matches only itself
      const exactEmail = email.replace(/[\\%_]/g, (c: string) => '\\' + c)
      const { data: kids } = await supabaseAdmin
        .from('students').select('id')
        .eq('school_id', caller.schoolId).ilike('parent_email', exactEmail).limit(1)
      if (!kids || kids.length === 0) {
        return reply({ error: "This parent has no child in your school, so you cannot reset this password." })
      }
    }

    const { error: updateError } = await supabaseAdmin.auth.admin.updateUserById(userId, { password: newPassword });
    if (updateError) return reply({ error: `Password Update Failed: ${updateError.message}` })

    return reply({ success: true })
  } catch (error: any) {
    return reply({ error: `Server Crash: ${error.message}` })
  }
})
