import { serve } from "https://deno.land/std@0.168.0/http/server.ts"
import { createClient } from "https://esm.sh/@supabase/supabase-js@2"

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
}

serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })

  try {
    const authHeader = req.headers.get('Authorization') ?? ''

    // Scoped as the calling user - we never trust a client-supplied school_id.
    const supabaseUser = createClient(
      Deno.env.get('SUPABASE_URL') ?? '',
      Deno.env.get('SUPABASE_ANON_KEY') ?? '',
      { global: { headers: { Authorization: authHeader } } }
    )

    const { data: { user }, error: userError } = await supabaseUser.auth.getUser()
    if (userError || !user) throw new Error('Not authenticated.')

    const { data: profile, error: profileError } = await supabaseUser
      .from('profiles')
      .select('school_id, role, email')
      .eq('id', user.id)
      .single()
    if (profileError || !profile) throw new Error('Profile not found.')
    if (!['admin', 'principal'].includes((profile.role || '').toLowerCase())) {
      throw new Error('Only a school admin can initiate a subscription payment.')
    }
    if (!profile.school_id) throw new Error('No school linked to this account.')

    const { tier } = await req.json()
    if (!tier) throw new Error('tier is required.')

    const supabaseAdmin = createClient(
      Deno.env.get('SUPABASE_URL') ?? '',
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '',
    )

    const { data: tierRow, error: tierError } = await supabaseAdmin
      .from('subscription_tiers')
      .select('price_per_term, label')
      .eq('tier', tier)
      .single()
    if (tierError || !tierRow) throw new Error('Unknown tier.')
    if (tierRow.price_per_term <= 0) throw new Error('This tier does not require payment.')

    const reference = `TRD-${profile.school_id}-${Date.now()}`
    const periodStart = new Date()
    const periodEnd = new Date(periodStart.getTime() + 90 * 24 * 60 * 60 * 1000)

    const paystackRes = await fetch('https://api.paystack.co/transaction/initialize', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${Deno.env.get('PAYSTACK_SECRET_KEY')}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        email: profile.email,
        amount: Math.round(tierRow.price_per_term * 100),
        reference,
        metadata: { school_id: profile.school_id, tier },
      }),
    })
    const paystackData = await paystackRes.json()
    if (!paystackRes.ok || !paystackData.status) {
      throw new Error(paystackData.message || 'Paystack initialization failed.')
    }

    const { error: insertError } = await supabaseAdmin
      .from('school_subscription_payments')
      .insert({
        school_id: profile.school_id,
        amount_paid: tierRow.price_per_term,
        payment_cycle: 'termly',
        tier_paid_for: tier,
        provider: 'paystack',
        status: 'pending',
        reference,
        subscription_period_start: periodStart.toISOString().slice(0, 10),
        subscription_period_end: periodEnd.toISOString().slice(0, 10),
      })
    if (insertError) throw insertError

    return new Response(JSON.stringify({
      status: 'success',
      authorization_url: paystackData.data.authorization_url,
      reference,
    }), { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 200 })

  } catch (error) {
    console.error('initiate-subscription-payment error:', error.message)
    return new Response(JSON.stringify({ error: error.message }), {
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      status: 400,
    })
  }
})
