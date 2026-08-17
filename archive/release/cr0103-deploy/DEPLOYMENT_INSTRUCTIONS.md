# CR-0103 Clean Deployment Package

Contains only the CR-0102 ai-scan authentication boundary, profiles RLS migration, rollback SQL, and staging tests.

Safety gates:

- Deploy only to an explicitly identified staging project.
- Do not use the repository helper deploy_edge_function.py.
- Never use --no-verify-jwt.
- Record the current Function version and profiles policies before changes.
- Stop if migration dry-run lists anything other than 0048.
- Never use production users, real payment, or production fixtures.

Follow docs/CR0103_DEPLOYMENT_GUIDE.md in the repository root. Verify SHA256SUMS.txt before deployment.