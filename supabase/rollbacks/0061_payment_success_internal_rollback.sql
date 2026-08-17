-- Roll back TASK-CR-0105-F by removing the internal settlement function.
-- The unsafe legacy four-argument function is intentionally NOT restored.
-- After rollback, external-provider payment finalization remains fail closed.

BEGIN;

REVOKE ALL ON FUNCTION public.process_payment_success(UUID)
  FROM PUBLIC, anon, authenticated, service_role;
DROP FUNCTION public.process_payment_success(UUID);

COMMIT;