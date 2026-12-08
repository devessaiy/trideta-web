// RETIRED (Phase 1, C10). Do not deploy until migration
// phase1/05_alert_push_via_queue.sql is live.
//
// This function used to send a push to every parent of a school for whatever
// title and text it was given, and it accepted the PUBLIC anon key. Anyone
// with the app's public key could use it to message parents.
//
// Alert pushes now go through the notification queue
// (public.notify_parents_on_alert -> notification_outbox -> notify-users),
// so nothing calls this function any more. It now refuses every request.
// The previous code is in git history (commit 4c6806e).

Deno.serve(() =>
  new Response(
    JSON.stringify({ error: "This function has been retired." }),
    { status: 410, headers: { "Content-Type": "application/json" } },
  )
);
