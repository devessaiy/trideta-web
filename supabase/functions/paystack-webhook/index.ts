import { serve } from "https://deno.land/std@0.168.0/http/server.ts"
import { createClient } from "https://esm.sh/@supabase/supabase-js@2"

async function verifySignature(body: string, signature: string, secret: string): Promise<boolean> {
  if (!signature || !secret) return false
  const enc = new TextEncoder()
  const key = await crypto.subtle.importKey(
    'raw', enc.encode(secret), { name: 'HMAC', hash: 'SHA-512' }, false, ['sign']
  )
  const sigBuffer = await crypto.subtle.sign('HMAC', key, enc.encode(body))
  const computed = Array.from(new Uint8Array(sigBuffer)).map(b => b.toString(16).padStart(2, '0')).join('')
  return computed === signature
}

serve(async (req) => {
  try {
    const rawBody = await req.text()
    const signature = req.headers.get('x-paystack-signature') ?? ''
    const secret = Deno.env.get('PAYSTACK_SECRET_KEY') ?? ''

    const isValid = await verifySignature(rawBody, signature, secret)
    if (!isValid) {
      console.error('paystack-webhook: invalid signature')
      return new Response('Invalid signature', { status: 401 })
    }

    const event = JSON.parse(rawBody)

    if (event.event === 'charge.success') {
      const reference = event.data.reference

      const supabaseAdmin = createClient(
        Deno.env.get('SUPABASE_URL') ?? '',
        Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '',
      )

      const { data: payment } = await supabaseAdmin
        .from('school_subscription_payments')
        .select('*')
        .eq('reference', reference)
        .single()

      if (payment && payment.status !== 'success') {
        // Never trust the webhook body alone - re-verify directly against Paystack's API.
        const verifyRes = await fetch(`https://api.paystack.co/transaction/verify/${reference}`, {
          headers: { Authorization: `Bearer ${secret}` },
        })
        const verifyData = await verifyRes.json()

        if (verifyRes.ok && verifyData.data?.status === 'success') {
          const paidNaira = verifyData.data.amount / 100
          if (Math.abs(paidNaira - Number(payment.amount_paid)) <= 1) {
            const { error: applyError } = await supabaseAdmin.rpc('apply_verified_payment', {
              p_reference: reference,
              p_school_id: payment.school_id,
              p_amount: payment.amount_paid,
              p_tier: payment.tier_paid_for,
              p_period_start: payment.subscription_period_start,
              p_period_end: payment.subscription_period_end,
            })
            if (applyError) console.error('paystack-webhook apply_verified_payment error:', applyError.message)
          } else {
            console.error('paystack-webhook: amount mismatch for reference', reference)
          }
        }
      }
    }

    return new Response('ok', { status: 200 })
  } catch (error) {
    console.error('paystack-webhook error:', error.message)
    return new Response('error', { status: 400 })
  }
})
