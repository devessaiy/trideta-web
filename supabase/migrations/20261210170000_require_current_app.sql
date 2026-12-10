-- Block app builds made before 2.2.0 (they have no in-app update prompt).
-- Applied live 2026-12-10 with the owner's approval.
--
-- Every PostgREST request runs public.require_current_app() first. Builds
-- compiled with Dart older than 3.14 (all versions before 2.2.0) get HTTP 426
-- with an "update" message. Browsers, edge functions and requests without a
-- Dart user-agent are never blocked. Builds 2.2.0+ are handled by the in-app
-- gate (public.app_release.min_build). No data is read or changed.
--
-- UNDO (old versions work again immediately):
--   alter role authenticator reset pgrst.db_pre_request;
--   notify pgrst, 'reload config';

create or replace function public.require_current_app()
returns void
language plpgsql
stable
set search_path = ''
as $$
declare
  hdr text := nullif(current_setting('request.headers', true), '');
  ua  text := coalesce(hdr::json->>'user-agent', '');
  m   text[];
begin
  -- Only the mobile app sends "Dart/x.y (dart:io)". Browsers, edge functions
  -- and anything unrecognised are always let through.
  m := regexp_match(ua, '^Dart/(\d+)\.(\d+)');
  if m is null then return; end if;
  if (m[1]::int, m[2]::int) < (3, 14) then
    raise sqlstate 'PT426' using
      message = 'Please update Trideta. This version no longer works. Get the new app at trideta.skynex.com.ng',
      hint = 'APP_UPDATE_REQUIRED';
  end if;
end;
$$;
grant execute on function public.require_current_app() to anon, authenticated;

alter role authenticator set pgrst.db_pre_request = 'public.require_current_app';
notify pgrst, 'reload config';
