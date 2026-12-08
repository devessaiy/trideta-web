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
    const supabaseUser = createClient(
      Deno.env.get('SUPABASE_URL') ?? '',
      Deno.env.get('SUPABASE_ANON_KEY') ?? '',
      { global: { headers: { Authorization: authHeader } } }
    )
    const { data: { user }, error: userError } = await supabaseUser.auth.getUser()
    if (userError || !user) throw new Error('Not authenticated.')

    const { data: profile } = await supabaseUser
      .from('profiles')
      .select('school_id, role')
      .eq('id', user.id)
      .single()

    const { reference } = await req.json()
    if (!reference) throw new Error('reference is required.')

    const supabaseAdmin = createClient(
      Deno.env.get('SUPABASE_URL') ?? '',
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '',
    )

    const { data: payment, error: paymentError } = await supabaseAdmin
      .from('school_subscription_payments')
      .select('*')
      .eq('reference', reference)
      .single()
    if (paymentError || !payment) throw new Error('Payment record not found.')

    // Ownership check: caller must belong to the school this payment was initiated for.
    if (!profile || profile.school_id !== payment.school_id) {
      throw new Error('This payment does not belong to your school.')
    }

    if (payment.status === 'success') {
      return new Response(JSON.stringify({ status: 'success', already_verified: true }), {
        headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 200,
      })
    }

    const verifyRes = await fetch(`https://api.paystack.co/transaction/verify/${reference}`, {
      headers: { Authorization: `Bearer ${Deno.env.get('PAYSTACK_SECRET_KEY')}` },
    })
    const verifyData = await verifyRes.json()

    if (!verifyRes.ok || verifyData.data?.status !== 'success') {
      await supabaseAdmin
        .from('school_subscription_payments')
        .update({ status: 'failed', updated_at: new Date().toISOString() })
        .eq('reference', reference)
      throw new Error('Payment was not successful.')
    }

    const paidNaira = verifyData.data.amount / 100
    if (Math.abs(paidNaira - Number(payment.amount_paid)) > 1) {
      throw new Error('Amount mismatch - refusing to activate subscription.')
    }

    const { error: applyError } = await supabaseAdmin.rpc('apply_verified_payment', {
      p_reference: reference,
      p_school_id: payment.school_id,
      p_amount: payment.amount_paid,
      p_tier: payment.tier_paid_for,
      p_period_start: payment.subscription_period_start,
      p_period_end: payment.subscription_period_end,
    })
    if (applyError) throw applyError

    return new Response(JSON.stringify({ status: 'success' }), {
      headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 200,
    })

  } catch (error) {
    console.error('verify-subscription-payment error:', error.message)
    return new Response(JSON.stringify({ error: error.message }), {
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      status: 400,
    })
  }
})
