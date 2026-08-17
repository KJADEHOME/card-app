-- Roll back TASK-CR-0105-D.
-- WARNING: this removes all payment callback audit records created after 0059.

BEGIN;

DROP TRIGGER IF EXISTS protect_payment_callback_audit_trigger
  ON public.payment_callbacks;
DROP TABLE IF EXISTS public.payment_callbacks;
DROP FUNCTION IF EXISTS public.protect_payment_callback_audit();

COMMIT;
