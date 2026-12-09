-- Phase 8, batch 1: security rules check "who is signed in" once per query
-- instead of once per row. APPLIED 2026-12-09 with owner approval (49 checker warnings -> 0).
--
-- Same meaning, only faster: inside every rule in schema public,
--   auth.uid() / auth.jwt() / auth.role() / auth.email()
--     -> (select auth.uid()) ...  (Supabase's documented fix, lint 0003)
--   get_my_school_id() / get_my_admin_school_id() / is_super_admin() / my_role()
--     -> (select public.get_my_school_id()) ...
-- These take no row data and are STABLE, so the value is the same for every
-- row; wrapping them in a sub-select lets Postgres work it out once.
-- Calls that take row data (check_is_tenant_admin(school_id), etc.) are left
-- as they are. Already-wrapped calls are skipped.
--
-- Simulated on live data 2026-12-09 (rolled back): 78 of 132 rules changed;
-- 190 checks (admin, teacher, bursar, parent, super admin x 38 tables) saw
-- exactly the same rows before and after. Time to read all tables:
-- admin 1559 -> 893 ms, teacher 1569 -> 892, super admin 814 -> 303,
-- bursar 2903 -> 2214, parent 3263 -> 2801.
--
-- Only rule expressions change (ALTER POLICY). No data is touched. The rules
-- as they were are in supabase/schema/baseline_2026-12-08.sql plus the
-- migrations since.

do $migrate$
declare
  pol record;
  nq text;
  nc text;
  changed int := 0;
begin
  for pol in select tablename, policyname, qual, with_check
               from pg_policies where schemaname = 'public' loop
    nq := regexp_replace(regexp_replace(pol.qual,
            '(?<!SELECT )auth\.(uid|jwt|role|email)\(\)', '(select auth.\1())', 'g'),
            '(?<!SELECT )(?<![.\w])(get_my_school_id|get_my_admin_school_id|is_super_admin|my_role)\(\)',
            '(select public.\1())', 'g');
    nc := regexp_replace(regexp_replace(pol.with_check,
            '(?<!SELECT )auth\.(uid|jwt|role|email)\(\)', '(select auth.\1())', 'g'),
            '(?<!SELECT )(?<![.\w])(get_my_school_id|get_my_admin_school_id|is_super_admin|my_role)\(\)',
            '(select public.\1())', 'g');
    if nq is distinct from pol.qual or nc is distinct from pol.with_check then
      execute format('alter policy %I on public.%I', pol.policyname, pol.tablename)
           || case when nq is not null then ' using (' || nq || ')' else '' end
           || case when nc is not null then ' with check (' || nc || ')' else '' end;
      changed := changed + 1;
    end if;
  end loop;
  raise notice 'rules rewritten: %', changed;
end
$migrate$;
