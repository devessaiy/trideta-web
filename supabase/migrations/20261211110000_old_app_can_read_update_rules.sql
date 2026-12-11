-- Old app builds (Dart before 3.14) are refused by require_current_app(), but
-- builds 2.1/2.2.0 have the in-app update gate, which reads app_release. The
-- refusal also hit that read, so those apps never learned they must update:
-- they kept running and every save failed quietly (reported by a school admin
-- on 2026-12-11). Let ONLY the app_release read through, so the old app shows
-- its "Update required" screen with the download button. app_release holds
-- version numbers and the download link only; its RLS is unchanged.
create or replace function public.require_current_app()
returns void
language plpgsql
stable
set search_path = ''
as $$
declare
  hdr  text := nullif(current_setting('request.headers', true), '');
  ua   text := coalesce(hdr::json->>'user-agent', '');
  path text := coalesce(current_setting('request.path', true), '');
  m    text[];
begin
  -- Only the mobile app sends "Dart/x.y (dart:io)". Browsers, edge functions
  -- and anything unrecognised are always let through.
  m := regexp_match(ua, '^Dart/(\d+)\.(\d+)');
  if m is null then return; end if;
  -- The update rules must always be readable, or the app cannot tell the
  -- user to update.
  if path ~ '^/(rest/v1/)?app_release/?$' then return; end if;
  if (m[1]::int, m[2]::int) < (3, 14) then
    raise sqlstate 'PT426' using
      message = 'Please update Trideta. This version no longer works. Get the new app at trideta.skynex.com.ng',
      hint = 'APP_UPDATE_REQUIRED';
  end if;
end;
$$;
