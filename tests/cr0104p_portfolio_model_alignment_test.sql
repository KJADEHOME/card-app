-- TASK-CR-0104-P validation. Run only after 0053 in isolated Beta/Staging.
-- This script audits the deployed definition and rolls back all fixture data.

SELECT pg_get_functiondef('public.refresh_user_portfolio(uuid)'::regprocedure)
  AS deployed_refresh_user_portfolio_definition;

DO $$
DECLARE
  v_definition TEXT;
BEGIN
  SELECT pg_get_functiondef('public.refresh_user_portfolio(uuid)'::regprocedure)
  INTO v_definition;

  IF v_definition NOT LIKE '%card_count = EXCLUDED.card_count%'
     OR v_definition NOT LIKE '%total_quantity = EXCLUDED.total_quantity%'
     OR v_definition NOT LIKE '%total_asset_value = EXCLUDED.total_asset_value%'
     OR v_definition NOT LIKE '%profit_percent = EXCLUDED.profit_percent%' THEN
    RAISE EXCEPTION 'FAIL DEFINITION: deployed refresh_user_portfolio is not the 0053 version';
  END IF;
END;
$$;

BEGIN;

CREATE TEMP TABLE cr0104p_fixture(user_id UUID NOT NULL) ON COMMIT DROP;

DO $$
DECLARE
  v_user UUID := gen_random_uuid();
BEGIN
  INSERT INTO cr0104p_fixture VALUES (v_user);
  INSERT INTO auth.users (
    instance_id, id, aud, role, email, encrypted_password,
    email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at, confirmation_token,
    email_change, email_change_token_new, recovery_token
  ) VALUES (
    '00000000-0000-0000-0000-000000000000', v_user,
    'authenticated', 'authenticated',
    'cr0104p-portfolio@example.test', '', NOW(),
    '{"provider":"email","providers":["email"]}'::jsonb,
    '{"username":"cr0104p_portfolio"}'::jsonb,
    NOW(), NOW(), '', '', '', ''
  );
END;
$$;

INSERT INTO public.portfolio_items (
  user_id, card_name, series, rarity, quantity,
  avg_buy_price, total_cost, current_price, profit_loss, profit_percent
)
SELECT user_id, 'CR0104P Card A', 'CR0104P Series', 'R',
       2, 10, 20, 15, 10, 50
FROM cr0104p_fixture;

INSERT INTO public.portfolio_items (
  user_id, card_name, series, rarity, quantity,
  avg_buy_price, total_cost, current_price, profit_loss, profit_percent
)
SELECT user_id, 'CR0104P Card B', 'CR0104P Series', 'SR',
       3, 4, 12, 5, 3, 25
FROM cr0104p_fixture;

DO $$
DECLARE
  v_user UUID;
  v_row public.user_portfolio%ROWTYPE;
BEGIN
  SELECT user_id INTO v_user FROM cr0104p_fixture;
  PERFORM public.refresh_user_portfolio(v_user);
  SELECT * INTO STRICT v_row FROM public.user_portfolio WHERE user_id = v_user;

  IF v_row.card_count <> 2
     OR v_row.total_quantity <> 5
     OR v_row.total_cost <> 32
     OR v_row.total_asset_value <> 45
     OR v_row.profit_loss <> 13
     OR v_row.profit_percent <> 40.63 THEN
    RAISE EXCEPTION
      'FAIL AGGREGATE: card_count %, qty %, cost %, value %, profit %, pct %',
      v_row.card_count, v_row.total_quantity, v_row.total_cost,
      v_row.total_asset_value, v_row.profit_loss, v_row.profit_percent;
  END IF;

  RAISE NOTICE 'PASS: refresh_user_portfolio aligned all six required fields';
END;
$$;

ROLLBACK;
