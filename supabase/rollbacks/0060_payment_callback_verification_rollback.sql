-- Roll back TASK-CR-0105-E metadata while preserving callback rows.

BEGIN;

ALTER TABLE public.payment_callbacks
  DROP CONSTRAINT IF EXISTS payment_callbacks_failed_reason_check;

ALTER TABLE public.payment_callbacks
  DROP COLUMN IF EXISTS failed_reason;

CREATE OR REPLACE FUNCTION public.protect_payment_callback_audit()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.provider IS DISTINCT FROM OLD.provider
     OR NEW.trade_no IS DISTINCT FROM OLD.trade_no
     OR NEW.payment_no IS DISTINCT FROM OLD.payment_no
     OR NEW.order_id IS DISTINCT FROM OLD.order_id
     OR NEW.amount IS DISTINCT FROM OLD.amount
     OR NEW.currency IS DISTINCT FROM OLD.currency
     OR NEW.raw_payload IS DISTINCT FROM OLD.raw_payload
     OR NEW.signature IS DISTINCT FROM OLD.signature
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'payment callback evidence is immutable'
      USING ERRCODE = 'P0001';
  END IF;

  IF OLD.verify_status IN ('verified', 'rejected')
     AND NEW.verify_status IS DISTINCT FROM OLD.verify_status THEN
    RAISE EXCEPTION 'payment callback verification status is terminal'
      USING ERRCODE = 'P0001';
  END IF;

  IF OLD.callback_status = 'processed'
     AND NEW.callback_status IS DISTINCT FROM OLD.callback_status THEN
    RAISE EXCEPTION 'processed payment callback status is terminal'
      USING ERRCODE = 'P0001';
  END IF;

  NEW.updated_at := NOW();
  RETURN NEW;
END;
$$;

COMMIT;
