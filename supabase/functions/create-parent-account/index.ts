// create-parent-account  v2  (STEP 1 gate + STEP 2 staff-email rule + existing-account handling)
// SECURITY: caller must be a signed-in school admin or the Trideta owner.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2"

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
}
const reply = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } })

const STAFF_MSG =
  "This email belongs to a school staff account on Trideta (an admin, teacher or bursar). Please register this parent with their phone number instead."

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
    if (!caller) return reply({ error: 'Please sign in again.' }, 401)
    const isSchoolAdmin = caller.role === 'admin' && !!caller.schoolId
    if (!(isSchoolAdmin || caller.isOwner)) {
      return reply({ error: 'You are not allowed to create parent accounts.' }, 403)
    }

    const supabaseAdmin = caller.admin
    const { email, password, phone, studentName, usePhoneForLogin } = await req.json()

    // 1. FORMAT PHONE TO E.164
    let formattedPhone = phone;
    if (formattedPhone) {
      formattedPhone = formattedPhone.replace(/\s+/g, '');
      if (formattedPhone.startsWith('0')) {
        formattedPhone = '+234' + formattedPhone.substring(1);
      } else if (!formattedPhone.startsWith('+')) {
        formattedPhone = '+234' + formattedPhone;
      }
    }

    if (usePhoneForLogin && (!formattedPhone || !password)) throw new Error("Phone and Password required.")
    if (!usePhoneForLogin && (!email || !password)) throw new Error("Email and Password required.")

    // 🔒 STEP 2: a REAL email that already has an account (phone logins can never collide)
    if (!usePhoneForLogin) {
      const lowerEmail = String(email).toLowerCase().trim()
      const { data: existingId } = await supabaseAdmin.rpc('get_user_id_by_email', { user_email: lowerEmail })

      if (existingId) {
        const { data: owner } = await supabaseAdmin.from('super_admins').select('id').eq('id', existingId).maybeSingle()
        const { data: prof } = await supabaseAdmin.from('profiles').select('id, role').eq('id', existingId).maybeSingle()
        const role = String(prof?.role ?? '').trim().toLowerCase()
        const isStaff = !!owner || (!!prof && role !== 'parent')

        if (isStaff) {
          // Grandfather: staff who ALREADY have a child admitted under this email keep working.
          const { data: kids } = await supabaseAdmin
            .from('students').select('id').eq('parent_email', lowerEmail).limit(1)
          if (kids && kids.length > 0) return reply({ message: "User exists" }, 200)
          return reply({ error: STAFF_MSG }, 400)
        }

        // Account exists but has no profile yet (e.g. parent signed in with Google first):
        // create ONLY the parent profile, and only if the email is verified.
        if (!prof) {
          const { data: au } = await supabaseAdmin.auth.admin.getUserById(existingId)
          if (au?.user?.email_confirmed_at) {
            const { error: insErr } = await supabaseAdmin.from('profiles').insert({
              id: existingId,
              role: 'parent',
              full_name: `Parent of ${studentName}`,
            })
            if (insErr) console.error("Profile insert warning:", insErr.message)
          }
        }
        // Same reply the app already understands for an existing parent account.
        return reply({ message: "User exists" }, 200)
      }
    }

    // 2. PREPARE AUTH PAYLOAD (PHANTOM EMAIL STRATEGY - unchanged)
    const userPayload: any = {
      password: password,
      user_metadata: { role: 'parent', display_name: `Parent of ${studentName}` }
    }
    if (usePhoneForLogin) {
      userPayload.email = `${formattedPhone}@trideta.com`;
      userPayload.email_confirm = true;
    } else {
      userPayload.email = email;
      userPayload.email_confirm = true;
    }

    // 3. CREATE AUTH USER (unchanged)
    const { data, error } = await supabaseAdmin.auth.admin.createUser(userPayload)
    if (error) {
      if (error.message.includes("already been registered")) {
        return reply({ message: "User exists" }, 200)
      }
      throw error
    }

    // 4. CREATE THE PUBLIC PROFILE (unchanged)
    const { error: profileError } = await supabaseAdmin.from('profiles').upsert({
      id: data.user.id,
      role: 'parent',
      full_name: `Parent of ${studentName}`,
    }, { onConflict: 'id' });
    if (profileError) console.error("Profile Upsert Warning:", profileError);

    return reply({ status: 'success', userId: data.user.id }, 200)
  } catch (error) {
    console.error("Edge Function Error:", (error as Error).message);
    return reply({ error: (error as Error).message }, 400)
  }
})
