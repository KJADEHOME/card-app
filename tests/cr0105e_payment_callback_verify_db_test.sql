-- TASK-CR-0105-E transactional metadata validation after 0059 + 0060.

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'payment_callbacks'
      AND column_name = 'failed_reason'
  ) THEN
    RAISE EXCEPTION 'FAIL: payment_callbacks.failed_reason is missing';
  END IF;
END;
$$;

CREATE TEMP TABLE cr0105e_fixture(
  user_id UUID NOT NULL,
  payment_no TEXT NOT NULL,
  rejected_callback_id UUID,
  verified_callback_id UUID
) ON COMMIT DROP;

DO $$
DECLARE v_user UUID := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(
    instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,
    raw_app_meta_data,raw_user_meta_data,created_at,updated_at,
    confirmation_token,email_change,email_change_token_new,recovery_token
  ) VALUES(
    '00000000-0000-0000-0000-000000000000',v_user,'authenticated','authenticated',
    'cr0105e@example.test','',NOW(),'{"provider":"email","providers":["email"]}'::JSONB,
    '{}'::JSONB,NOW(),NOW(),'','','',''
  );

  INSERT INTO public.payment_orders(
    payment_no,business_type,user_id,provider,amount,subject,status
  ) VALUES(
    'PAY-CR0105E-001','recharge',v_user,'alipay',100,'CR0105E verify test','pending'
  );

  INSERT INTO cr0105e_fixture(user_id,payment_no)
  VALUES(v_user,'PAY-CR0105E-001');
END;
$$;

-- Rejected verification requires a stable reason and is terminal.
WITH c AS (
  INSERT INTO public.payment_callbacks(
    provider,trade_no,payment_no,amount,currency,raw_payload,signature,
    verify_status,callback_status,failed_reason
  )
  SELECT 'alipay','ALI-CR0105E-REJECT',payment_no,100,'CNY','{"fixture":true}'::JSONB,
    'invalid-signature','rejected','failed','SIGNATURE_INVALID'
  FROM cr0105e_fixture
  RETURNING id
)
UPDATE cr0105e_fixture SET rejected_callback_id=(SELECT id FROM c);

-- Verified callbacks require verified_at and no failure reason.
WITH c AS (
  INSERT INTO public.payment_callbacks(
    provider,trade_no,payment_no,amount,currency,raw_payload,signature,
    verify_status,callback_status,verified_at
  )
  SELECT 'wechat','WX-CR0105E-VERIFIED',payment_no,100,'CNY','{"fixture":true}'::JSONB,
    'valid-signature','verified','pending',NOW()
  FROM cr0105e_fixture
  RETURNING id
)
UPDATE cr0105e_fixture SET verified_callback_id=(SELECT id FROM c);

DO $$
DECLARE f cr0105e_fixture%ROWTYPE;
BEGIN
  SELECT * INTO f FROM cr0105e_fixture;

  BEGIN
    UPDATE public.payment_callbacks
    SET failed_reason='CHANGED_REASON'
    WHERE id=f.rejected_callback_id;
    RAISE EXCEPTION 'FAIL: terminal failed_reason was mutable';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN NULL;
  END;

  BEGIN
    INSERT INTO public.payment_callbacks(
      provider,trade_no,payment_no,amount,currency,raw_payload,signature,
      verify_status,callback_status
    ) VALUES(
      'alipay','ALI-CR0105E-MISSING-REASON',f.payment_no,100,'CNY','{}'::JSONB,
      'bad','rejected','failed'
    );
    RAISE EXCEPTION 'FAIL: rejected callback without failed_reason was accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO public.payment_callbacks(
      provider,trade_no,payment_no,amount,currency,raw_payload,signature,
      verify_status,callback_status,verified_at,failed_reason
    ) VALUES(
      'alipay','ALI-CR0105E-VERIFIED-REASON',f.payment_no,100,'CNY','{}'::JSONB,
      'good','verified','pending',NOW(),'SHOULD_BE_NULL'
    );
    RAISE EXCEPTION 'FAIL: verified callback with failed_reason was accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  IF (SELECT verify_status FROM public.payment_callbacks WHERE id=f.rejected_callback_id) <> 'rejected'
     OR (SELECT failed_reason FROM public.payment_callbacks WHERE id=f.rejected_callback_id) <> 'SIGNATURE_INVALID'
     OR (SELECT verify_status FROM public.payment_callbacks WHERE id=f.verified_callback_id) <> 'verified'
     OR (SELECT failed_reason FROM public.payment_callbacks WHERE id=f.verified_callback_id) IS NOT NULL THEN
    RAISE EXCEPTION 'FAIL: verification audit state mismatch';
  END IF;

  RAISE NOTICE 'PASS: verification result metadata, failure reason and terminal audit protection';
END;
$$;

ROLLBACK;
