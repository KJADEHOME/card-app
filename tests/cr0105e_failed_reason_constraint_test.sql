-- CR-0105-E failed_reason constraint regression test. All writes roll back.
BEGIN;

DO $test$
DECLARE
  v_definition text;
  v_suffix text := substr(md5(clock_timestamp()::text), 1, 12);
  v_user uuid := gen_random_uuid();
  v_payment_no text;
  v_violated_constraint text;
BEGIN
  v_payment_no := 'PAY-REASON-' || v_suffix;

  SELECT pg_get_constraintdef(c.oid) INTO v_definition
  FROM pg_constraint c
  JOIN pg_class t ON t.oid = c.conrelid
  JOIN pg_namespace n ON n.oid = t.relnamespace
  WHERE n.nspname = 'public' AND t.relname = 'payment_callbacks'
    AND c.conname = 'payment_callbacks_failed_reason_check';

  IF v_definition IS NULL
     OR position('failed_reason IS NOT NULL' in v_definition) = 0 THEN
    RAISE EXCEPTION 'FAIL: strict failed_reason constraint is missing';
  END IF;

  INSERT INTO auth.users(
    instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,
    raw_app_meta_data,raw_user_meta_data,created_at,updated_at,
    confirmation_token,email_change,email_change_token_new,recovery_token
  ) VALUES(
    '00000000-0000-0000-0000-000000000000',v_user,'authenticated','authenticated',
    'reason-' || v_suffix || '@example.test','',NOW(),
    '{"provider":"email","providers":["email"]}'::jsonb,'{}'::jsonb,
    NOW(),NOW(),'','','',''
  );

  INSERT INTO public.payment_orders(
    payment_no,business_type,user_id,provider,amount,subject,status
  ) VALUES(v_payment_no,'recharge',v_user,'alipay',1,'failed_reason test','pending');

  BEGIN
    INSERT INTO public.payment_callbacks
      (provider,trade_no,payment_no,amount,currency,raw_payload,signature,
       verify_status,callback_status,failed_reason)
    VALUES('alipay','null_' || v_suffix,v_payment_no,1,'CNY','{}'::jsonb,'test',
           'rejected','failed',NULL);
    RAISE EXCEPTION 'FAIL: rejected callback with NULL failed_reason was accepted';
  EXCEPTION WHEN check_violation THEN
    GET STACKED DIAGNOSTICS v_violated_constraint = CONSTRAINT_NAME;
    IF v_violated_constraint <> 'payment_callbacks_failed_reason_check' THEN RAISE; END IF;
  END;

  BEGIN
    INSERT INTO public.payment_callbacks
      (provider,trade_no,payment_no,amount,currency,raw_payload,signature,
       verify_status,callback_status,failed_reason)
    VALUES('alipay','blank_' || v_suffix,v_payment_no,1,'CNY','{}'::jsonb,'test',
           'rejected','failed','   ');
    RAISE EXCEPTION 'FAIL: rejected callback with blank failed_reason was accepted';
  EXCEPTION WHEN check_violation THEN
    GET STACKED DIAGNOSTICS v_violated_constraint = CONSTRAINT_NAME;
    IF v_violated_constraint <> 'payment_callbacks_failed_reason_check' THEN RAISE; END IF;
  END;

  INSERT INTO public.payment_callbacks
    (provider,trade_no,payment_no,amount,currency,raw_payload,signature,
     verify_status,callback_status,failed_reason)
  VALUES('alipay','valid_' || v_suffix,v_payment_no,1,'CNY','{}'::jsonb,'test',
         'rejected','failed','SIGNATURE_INVALID');

  RAISE NOTICE 'PASS: strict failed_reason constraint rejects NULL/blank and accepts stable reasons';
END
$test$;

ROLLBACK;
