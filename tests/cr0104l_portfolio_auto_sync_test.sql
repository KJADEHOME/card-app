-- TASK-CR-0104-L staging-only transactional database test.
-- Run after migration 0051 in an isolated staging database.

BEGIN;

CREATE TEMP TABLE cr0104l_fixture (
  user_id uuid NOT NULL,
  collection_id uuid,
  portfolio_id uuid,
  original_current_price numeric
) ON COMMIT DROP;

DO $$
DECLARE
  v_user uuid := gen_random_uuid();
BEGIN
  INSERT INTO cr0104l_fixture (user_id) VALUES (v_user);

  INSERT INTO auth.users (
    instance_id, id, aud, role, email, encrypted_password,
    email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at, confirmation_token,
    email_change, email_change_token_new, recovery_token
  ) VALUES (
    '00000000-0000-0000-0000-000000000000', v_user,
    'authenticated', 'authenticated',
    'cr0104l-portfolio@example.test', '', now(),
    '{"provider":"email","providers":["email"]}'::jsonb,
    '{"username":"cr0104l_portfolio"}'::jsonb,
    now(), now(), '', '', '', ''
  );
END;
$$;

-- Case A: one successful AI-style collection creates one portfolio item.
WITH inserted AS (
  INSERT INTO public.user_collections (
    user_id, card_name, series, rarity, card_image,
    purchase_price, current_price, quantity, source
  )
  SELECT
    user_id, 'CR0104L Test Card', 'CR0104L Series', 'R',
    'https://example.test/cr0104l.jpg', 10, 12, 1, 'AI_SCAN'
  FROM cr0104l_fixture
  RETURNING id, user_id
)
UPDATE cr0104l_fixture AS f
SET collection_id = i.id
FROM inserted AS i
WHERE f.user_id = i.user_id;

DO $$
DECLARE
  v_user uuid;
  v_collection uuid;
  v_portfolio uuid;
  v_item_count integer;
  v_aggregate_count integer;
BEGIN
  SELECT user_id, collection_id INTO v_user, v_collection FROM cr0104l_fixture;

  SELECT count(*)
    INTO v_item_count
  FROM public.portfolio_items
  WHERE user_id = v_user AND collection_id = v_collection;

  IF v_item_count <> 1 THEN
    RAISE EXCEPTION 'FAIL A: expected one portfolio item, got %', v_item_count;
  END IF;

  SELECT id INTO v_portfolio
  FROM public.portfolio_items
  WHERE user_id = v_user AND collection_id = v_collection
  LIMIT 1;

  SELECT count(*) INTO v_aggregate_count
  FROM public.user_portfolio WHERE user_id = v_user;
  IF v_aggregate_count <> 1 THEN
    RAISE EXCEPTION 'FAIL A: expected one user_portfolio row, got %', v_aggregate_count;
  END IF;

  UPDATE cr0104l_fixture
  SET portfolio_id = v_portfolio,
      original_current_price = (
        SELECT current_price FROM public.portfolio_items WHERE id = v_portfolio
      );

  RAISE NOTICE 'PASS A: collection, portfolio item and aggregate are 1/1/1';
END;
$$;

-- Case B: an equivalent existing asset is skipped and never overwritten.
INSERT INTO public.user_collections (
  user_id, card_name, series, rarity,
  purchase_price, current_price, quantity, source
)
SELECT
  user_id, 'CR0104L Test Card', 'CR0104L Series', 'R',
  999, 999, 1, 'AI_SCAN'
FROM cr0104l_fixture;

DO $$
DECLARE
  v_user uuid;
  v_portfolio uuid;
  v_original numeric;
  v_count integer;
  v_current numeric;
BEGIN
  SELECT user_id, portfolio_id, original_current_price
    INTO v_user, v_portfolio, v_original
  FROM cr0104l_fixture;

  SELECT count(*) INTO v_count
  FROM public.portfolio_items
  WHERE user_id = v_user
    AND card_name = 'CR0104L Test Card'
    AND series = 'CR0104L Series'
    AND rarity = 'R';

  SELECT current_price INTO v_current
  FROM public.portfolio_items WHERE id = v_portfolio;

  IF v_count <> 1 THEN
    RAISE EXCEPTION 'FAIL B: duplicate portfolio items created: %', v_count;
  END IF;
  IF v_current IS DISTINCT FROM v_original THEN
    RAISE EXCEPTION 'FAIL B: existing asset was overwritten: % -> %', v_original, v_current;
  END IF;

  RAISE NOTICE 'PASS B: duplicate asset skipped and existing asset unchanged';
END;
$$;

ROLLBACK;
