-- TASK-CR-0104-F2 staging tests
-- Execute only after 0049 in an isolated staging database.
-- All fixtures and changes are rolled back.

BEGIN;

CREATE TEMP TABLE cr0104f2_fixture (
  user_id uuid NOT NULL,
  admin_id uuid NOT NULL,
  super_admin_id uuid NOT NULL
) ON COMMIT DROP;

DO $$
DECLARE
  v_user uuid := gen_random_uuid();
  v_admin uuid := gen_random_uuid();
  v_super uuid := gen_random_uuid();
BEGIN
  INSERT INTO cr0104f2_fixture VALUES (v_user, v_admin, v_super);

  INSERT INTO auth.users (
    instance_id, id, aud, role, email, encrypted_password,
    email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at, confirmation_token,
    email_change, email_change_token_new, recovery_token
  )
  VALUES
    ('00000000-0000-0000-0000-000000000000', v_user, 'authenticated', 'authenticated',
     'cr0104f2-user@example.test', '', now(),
     '{"provider":"email","providers":["email"]}'::jsonb,
     '{"username":"CR0104F2 User","avatar_url":"https://example.test/avatar.png","role":"super_admin","merchant_verified":true}'::jsonb,
     now(), now(), '', '', '', ''),
    ('00000000-0000-0000-0000-000000000000', v_admin, 'authenticated', 'authenticated',
     'cr0104f2-admin@example.test', '', now(),
     '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
     now(), now(), '', '', '', ''),
    ('00000000-0000-0000-0000-000000000000', v_super, 'authenticated', 'authenticated',
     'cr0104f2-super@example.test', '', now(),
     '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
     now(), now(), '', '', '', '');

  -- Privileged fixture setup after the trigger proves safe role defaults.
  UPDATE public.profiles SET role = 'admin' WHERE id = v_admin;
  UPDATE public.profiles SET role = 'super_admin' WHERE id = v_super;
END;
$$;

GRANT SELECT ON cr0104f2_fixture TO authenticated;

-- Case A: Auth insert automatically creates exactly one safe profile.
DO $$
DECLARE
  v_user uuid;
  v_count integer;
  v_role text;
  v_username text;
  v_avatar text;
BEGIN
  SELECT user_id INTO v_user FROM cr0104f2_fixture;
  SELECT count(*), max(role), max(username), max(avatar_url)
    INTO v_count, v_role, v_username, v_avatar
  FROM public.profiles WHERE id = v_user;

  IF v_count <> 1 THEN RAISE EXCEPTION 'FAIL A: expected one profile, got %', v_count; END IF;
  IF v_role <> 'user' THEN RAISE EXCEPTION 'FAIL A: unsafe role %', v_role; END IF;
  IF v_username IS NULL OR v_username !~ '^cr0104f2_user_[0-9a-f]{32}$' THEN
    RAISE EXCEPTION 'FAIL A: generated username invalid: %', v_username;
  END IF;
  IF v_avatar <> 'https://example.test/avatar.png' THEN
    RAISE EXCEPTION 'FAIL A: avatar mismatch';
  END IF;
  RAISE NOTICE 'PASS A: Auth user received one safe profile with role=user';
END;
$$;

-- Case B/C: ordinary authenticated caller cannot INSERT and can update only
-- username/avatar_url on its own row.
SELECT set_config(
  'request.jwt.claims',
  json_build_object('sub', user_id, 'role', 'authenticated')::text,
  true
) FROM cr0104f2_fixture;
SET LOCAL ROLE authenticated;

DO $$
DECLARE
  v_blocked boolean := false;
BEGIN
  BEGIN
    INSERT INTO public.profiles (id, username, avatar_url)
    VALUES (gen_random_uuid(), 'forbidden_insert', NULL);
  EXCEPTION WHEN insufficient_privilege THEN
    v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'FAIL B: authenticated INSERT was not denied'; END IF;
  RAISE NOTICE 'PASS B: ordinary user cannot INSERT profiles';
END;
$$;

DO $$
DECLARE
  v_user uuid;
  v_blocked boolean := false;
  v_username text;
  v_avatar text;
BEGIN
  SELECT user_id INTO v_user FROM cr0104f2_fixture;

  UPDATE public.profiles
  SET username = 'cr0104f2_updated', avatar_url = 'https://example.test/new.png'
  WHERE id = v_user;

  SELECT username, avatar_url INTO v_username, v_avatar
  FROM public.profiles WHERE id = v_user;
  IF v_username <> 'cr0104f2_updated' OR v_avatar <> 'https://example.test/new.png' THEN
    RAISE EXCEPTION 'FAIL C: allowed fields did not update';
  END IF;

  BEGIN
    UPDATE public.profiles SET role = 'admin' WHERE id = v_user;
  EXCEPTION WHEN insufficient_privilege THEN
    v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'FAIL C: role update was not denied'; END IF;
  RAISE NOTICE 'PASS C: own username/avatar update allowed; role update denied';
END;
$$;
RESET ROLE;

-- Case D: existing admin and super_admin require_admin boundary is unchanged.
DO $$
DECLARE
  v_id uuid;
  v_result uuid;
BEGIN
  SELECT admin_id INTO v_id FROM cr0104f2_fixture;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_id, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT public.require_admin() INTO v_result;
  RESET ROLE;
  IF v_result <> v_id THEN RAISE EXCEPTION 'FAIL D: admin require_admin mismatch'; END IF;

  SELECT super_admin_id INTO v_id FROM cr0104f2_fixture;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_id, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT public.require_admin() INTO v_result;
  RESET ROLE;
  IF v_result <> v_id THEN RAISE EXCEPTION 'FAIL D: super_admin require_admin mismatch'; END IF;

  RAISE NOTICE 'PASS D: admin and super_admin boundaries unchanged';
END;
$$;

ROLLBACK;