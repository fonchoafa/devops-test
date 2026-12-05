# Extras: what goes beyond the brief

## Security

- **Keyless CI authentication.** GitHub Actions authenticates with Workload Identity Federation, so there is no service account JSON key in GitHub or on a laptop. The provider has an attribute condition limiting it to this one repository, so another repository cannot use it.
- **Dedicated runtime service account** with only `roles/cloudsql.client` and `secretAccessor` on a single secret, instead of the default Compute Engine account.
- **Secret Manager** holds the database password. Cloud Run reads it through a secret reference, so the value never appears in the service configuration or in plain text outputs (`sensitive = true` everywhere it passes through Terraform).
- **Ingress locked to the load balancer.** The `run.app` URL returns 404 for outside callers. The only way in is the HTTPS load balancer, which is where WAF rules (Cloud Armor) would attach.
- **Verbose errors stay in the logs.** The application logs the real PDO error to Cloud Logging and returns a generic message to clients.
- **Immutable, traceable images**: tagged with the commit SHA, never `latest`.
- **Secrets kept out of Git**: `.gitignore` covers state, plan files and `.terraform/`, and CI passes the password only as an environment variable.

## Infrastructure

- **Three reusable modules** (`cloud-sql`, `cloud-run`, `load-balancer`) with validated variables (for example the certificate mode).
- **HTTPS with a switchable certificate**: `none`, `self_signed` (instant, no domain required) or `managed` (Google-managed on a free `<ip>.sslip.io` name). One variable changes it, and the HTTP listener redirects to HTTPS automatically.
- **Global load balancer with a split path**: `/static/*` goes to a Cloud Storage backend bucket with Cloud CDN, and everything else goes to Cloud Run.
- **Multi-container Cloud Run service** with startup ordering, so Nginx waits for PHP-FPM.
- **Refactoring without downtime**: a `moved` block renames a resource without destroying it.
- **API enablement as code** (`google_project_service`), so a fresh project needs no manual console steps.
- **Random suffix on the Cloud SQL name** to avoid the name-reuse restriction.

## CI/CD

- **Quality gates before any deploy**: PHPUnit, `terraform fmt -check` and `terraform validate`.
- **Integration smoke test in CI**: both images are started together in the same shared-network layout as Cloud Run, and `/health` and a static file are requested before anything is pushed.
- **Deployment through Terraform**, so the state always reflects what is running.
- **Post-deploy verification through the load balancer**, which proves the whole path (LB, ingress, Nginx, PHP, database) after each release.
- **`concurrency` control** so two deployments never apply at the same time, in addition to the state lock.
- **The Bash script runs in the pipeline** as the last step, which shows it works outside a developer's machine.

## Bash tooling

- Meaningful **exit codes** for each failure type, so callers can react (usage, dependency, authentication, not found, invalid result, health check).
- **Clean stdout** (only the IP), with logs on stderr and in a log file, so the script composes in pipelines: `IP=$(scripts/get_lb_ip.sh prod)`.
- **Windows-aware**: prefers `gcloud.cmd` after a real failure with Git Bash was diagnosed.

## Documentation

- `README.md`: setup, usage, troubleshooting, and the problems I hit with their fixes
- `dr.md`: recovery objectives, runbooks and the target database configuration
- Terraform and workflow files carry comments with links to the relevant Google Cloud documentation

## What I would build next

1. **Terraform plan on pull requests**, posted as a comment, with `apply` behind a protected environment and required reviewers
2. **Cloud Armor** policy (rate limiting, OWASP rules) on the backend service
3. **Observability as code**: uptime check on `/health`, alert policies, a dashboard and an SLO
4. **Private networking**: Cloud SQL private IP, Direct VPC egress, and VPC Service Controls
5. **Supply-chain controls**: Trivy image scanning in CI, Binary Authorization, GitHub Actions pinned to commit SHAs, Dependabot
6. **IAM**: replace the broad deployer roles with a custom role containing only the permissions Terraform uses, and use separate identities for plan (read-only) and apply
7. **Multi-environment layout**: `dev` and `prod` tfvars with separate state prefixes and a `name_prefix` variable that the script already understands
8. **Cloud Build** as the image builder, with build provenance (SLSA) attached to the images
9. **Cost guardrails**: budget alerts and per-environment scaling limits
