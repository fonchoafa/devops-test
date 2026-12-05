# DevOps Technical Test: PHP-FPM + Nginx on Cloud Run

A small PHP application deployed on Google Cloud with Terraform and GitHub Actions.

- **Cloud Run** service with two containers: Nginx (ingress) and PHP-FPM (sidecar)
- **Cloud SQL** for MySQL, reached from PHP over the Cloud SQL Unix socket
- **Cloud Storage** bucket for static files, served at `/static/*`
- **Global HTTPS load balancer** with a reserved public IP
- **GitHub Actions** pipeline: tests, build, push, deploy, with keyless authentication
- **Bash script** that reports the application's public IP

Other documents: [`dr.md`](dr.md) (disaster recovery strategy) and [`extra.md`](extra.md) (extra features and design notes).

## Architecture

```
Internet
   |
   v
Global external Application Load Balancer  (reserved static IP, HTTP -> HTTPS redirect)
   |-- /static/*  --> backend bucket (Cloud Storage + Cloud CDN)
   '-- /*         --> serverless NEG --> Cloud Run service (ingress: load balancer only)
                                          |-- container "nginx"   : listens on :8080, the only exposed port
                                          '-- container "php"     : PHP-FPM on :9000 (sidecar)
                                                  |-- DB_PASSWORD from Secret Manager
                                                  '-- /cloudsql socket --> Cloud SQL (MySQL 8.0)

Images: Artifact Registry (tagged with the git SHA)      State: GCS bucket
```

The two containers share one network namespace, so Nginx reaches PHP-FPM at `127.0.0.1:9000`. Only the Nginx container exposes a port.

**About "the public IP".** Cloud Run services have no dedicated IP address. Traffic enters through the load balancer, so the application's public IP is the load balancer's reserved global address (`google_compute_global_address.lb`). The Bash script reads that address.

## Repository layout

```
.
├── .github/workflows/deploy.yml     CI/CD pipeline
├── app/
│   ├── Dockerfile.php               PHP-FPM image (pdo_mysql)
│   ├── Dockerfile.nginx             Nginx image
│   ├── nginx/default.conf.template  Nginx config, ${PORT} filled in at startup
│   ├── php/zzz-app.conf             PHP-FPM pool config
│   ├── src/{index.php,db.php}       application code
│   ├── static/                      static files (synced to the bucket by CI)
│   └── tests/DbTest.php             PHPUnit tests
├── scripts/get_lb_ip.sh             prints the load balancer's public IP
└── terraform/
    ├── main.tf variables.tf outputs.tf versions.tf providers.tf terraform.tfvars
    └── modules/{cloud-sql,cloud-run,load-balancer}/
```

## Prerequisites

- A GCP project with billing enabled (this test uses `devops-test-516703`, region `europe-west1`)
- `gcloud` CLI, Terraform (the workflow pins 1.9.8), Docker
- Bash (Git Bash or WSL on Windows) for the script
- PHP 8.3 and Composer, only if you want to run the tests locally

## Setup

### 1. Authenticate

```bash
gcloud auth login
gcloud auth application-default login   # the credentials Terraform uses
gcloud config set project devops-test-516703
```

### 2. Create the remote state bucket (one time)

Terraform cannot create its own backend, so create the bucket first. Versioning lets you recover earlier state.

```bash
gcloud storage buckets create gs://devops-test-516703-tfstate \
  --location=europe-west1 --uniform-bucket-level-access
gcloud storage buckets update gs://devops-test-516703-tfstate --versioning
```

The backend is configured in `terraform/versions.tf` (`bucket = "devops-test-516703-tfstate"`, `prefix = "terraform/state"`).

### 3. Set the Terraform variables

Non-secret values are in `terraform/terraform.tfvars`:

```hcl
project_id              = "devops-test-516703"
region                  = "europe-west1"
static_site_bucket_name = "devops-test-516703-static-site"   # globally unique
sql_instance_name       = "devops-test-mysql"                # a random suffix is appended
database_name           = "appdb"
db_user                 = "appuser"
cloud_run_ingress       = "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"
```

Secrets and per-deploy values come from environment variables and are never written to a file:

| Variable              | Meaning                                                | Example                                                 |
| --------------------- | ------------------------------------------------------ | ------------------------------------------------------- |
| `TF_VAR_db_password`  | Password of the application DB user                    | `export TF_VAR_db_password='...'`                       |
| `TF_VAR_image_tag`    | Image tag to deploy (git SHA)                          | `export TF_VAR_image_tag=$(git rev-parse --short HEAD)` |
| `TF_VAR_lb_cert_mode` | Optional: `none`, `self_signed` (default) or `managed` | `export TF_VAR_lb_cert_mode=self_signed`                |

PowerShell: `$env:TF_VAR_db_password = '...'`.

### 4. First deployment (manual)

The Cloud Run service needs images that already exist in the registry, so the first run has two phases.

```bash
cd terraform
terraform init

# Phase 1: enable APIs and create the Artifact Registry repository.
# (PowerShell: quote the argument -> '-target=google_artifact_registry_repository.app')
terraform apply -target=google_artifact_registry_repository.app
```

Build and push the images:

```bash
gcloud auth configure-docker europe-west1-docker.pkg.dev
REG=europe-west1-docker.pkg.dev/devops-test-516703/app-images
TAG=$(git rev-parse --short HEAD)

docker build -f app/Dockerfile.php   -t $REG/php-app:$TAG   app
docker build -f app/Dockerfile.nginx -t $REG/nginx-app:$TAG app
docker push $REG/php-app:$TAG
docker push $REG/nginx-app:$TAG
```

Phase 2: deploy everything else.

```bash
cd terraform
export TF_VAR_image_tag=$TAG
terraform plan -out=tfplan      # always review the plan
terraform apply tfplan

# Upload the static files that the load balancer serves at /static/*
gcloud storage rsync ../app/static gs://$(terraform output -raw static_bucket_name)/static --recursive
```

After the first apply, **the pipeline does all of this on every push to `main`** (see below).

### 5. Run the tests locally (optional)

```bash
cd app && composer install && vendor/bin/phpunit
```

## Accessing the application

Get the public IP with the script:

```bash
scripts/get_lb_ip.sh prod            # prints the IP, e.g. 8.233.28.75
scripts/get_lb_ip.sh prod --check    # also requests https://<ip>/health
```

Then call it. The default certificate is self-signed, so use `-k` with curl (browsers show a warning):

```bash
IP=$(scripts/get_lb_ip.sh prod)
curl -k https://$IP/               # {"status":"ok","database":"appdb","mysql":"8.0.x","transport":"unix_socket"}
curl -k https://$IP/health         # {"status":"ok"}
curl -k https://$IP/static/hello.txt
curl -i http://$IP/                # 301 redirect to HTTPS
```

The Cloud Run `run.app` URL does **not** work directly. Ingress is restricted to the load balancer, which is what the first command in the CI health check also verifies.

### HTTPS options

| `lb_cert_mode`          | Behaviour                                                                                                                                                          |
| ----------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `self_signed` (default) | Works immediately, no domain needed. Browsers warn.                                                                                                                |
| `managed`               | Google-managed certificate for `<ip>.sslip.io` (free wildcard DNS). Provisioning takes 15 to 60 minutes, and can fail if the CA cannot validate the shared domain. |
| `none`                  | HTTP only.                                                                                                                                                         |

A real deployment would use a managed certificate on a domain you own.

## The Bash script: `scripts/get_lb_ip.sh`

```
scripts/get_lb_ip.sh <dev|staging|prod> [--check]
```

- Looks up the reserved global address: `<prefix>-ip` for `prod`, `<prefix>-<env>-ip` otherwise
- Prints only the IP on stdout, so it can be used in other scripts. Logs go to stderr and `logs/get_lb_ip.log`
- Error handling with specific exit codes: `2` usage, `3` missing dependency, `4` not authenticated, `5` address not found, `6` invalid IP, `7` health check failed
- Uses `gcloud.cmd` on Windows, plain `gcloud` elsewhere. Override with `GCLOUD=...`, `PROJECT_ID=...` or `NAME_PREFIX=...`

## CI/CD pipeline (`.github/workflows/deploy.yml`)

| Job      | Runs on                               | Steps                                                                                                                                                                      |
| -------- | ------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `test`   | pull requests and pushes              | PHPUnit, `terraform fmt -check`, `terraform validate`                                                                                                                      |
| `deploy` | pushes to `main`, after `test` passes | authenticate, build both images, smoke-test them together, push, `terraform plan` and `apply`, sync static files, check `/health` through the load balancer, report the IP |

Design points:

- **Keyless authentication.** GitHub's OIDC token is exchanged for short-lived credentials through Workload Identity Federation. No service account key is stored anywhere. The provider only trusts this repository.
- **Immutable tags.** Images are tagged with the commit SHA, never `latest`, and Terraform deploys that tag.
- **Deployment through Terraform**, so there is no drift between `gcloud` deploys and the state.
- **`concurrency` group** prevents two applies from running at once. Remote state is also locked by the GCS backend.

### One-time CI setup

```bash
PROJECT_ID=devops-test-516703
PROJECT_NUMBER=$(gcloud projects describe $PROJECT_ID --format='value(projectNumber)')
GH_REPO=fonchoafa/devops-test
SA=github-deployer@$PROJECT_ID.iam.gserviceaccount.com

gcloud iam service-accounts create github-deployer --display-name "GitHub Actions deployer"

# Broad for this test. Scope down for production (see "Production readiness").
for r in run.admin compute.admin cloudsql.admin secretmanager.admin artifactregistry.admin \
         storage.admin iam.serviceAccountAdmin iam.serviceAccountUser \
         resourcemanager.projectIamAdmin serviceusage.serviceUsageAdmin; do
  gcloud projects add-iam-policy-binding $PROJECT_ID --member="serviceAccount:$SA" --role="roles/$r" --condition=None
done

gcloud iam workload-identity-pools create github --location=global
gcloud iam workload-identity-pools providers create-oidc github-provider \
  --location=global --workload-identity-pool=github \
  --issuer-uri="https://token.actions.githubusercontent.com" \
  --attribute-mapping="google.subject=assertion.sub,attribute.repository=assertion.repository" \
  --attribute-condition="assertion.repository=='$GH_REPO'"

gcloud iam service-accounts add-iam-policy-binding $SA --role=roles/iam.workloadIdentityUser \
  --member="principalSet://iam.googleapis.com/projects/$PROJECT_NUMBER/locations/global/workloadIdentityPools/github/attribute.repository/$GH_REPO"
```

Then add these **GitHub repository secrets** (Settings, Secrets and variables, Actions):

| Secret                | Value                                                                                               |
| --------------------- | --------------------------------------------------------------------------------------------------- |
| `WIF_PROVIDER`        | `projects/<PROJECT_NUMBER>/locations/global/workloadIdentityPools/github/providers/github-provider` |
| `WIF_SERVICE_ACCOUNT` | `github-deployer@devops-test-516703.iam.gserviceaccount.com`                                        |
| `DB_PASSWORD`         | the database password, passed to Terraform as `TF_VAR_db_password`                                  |

## Design decisions

- **Sidecar instead of one container with supervisord.** One process per container, independent images, and Cloud Run starts PHP first (`depends_on`) so Nginx never receives traffic before PHP-FPM is ready.
- **Unix socket to Cloud SQL** through Cloud Run's built-in Cloud SQL connection: no authorized networks and no public database access from the internet.
- **Secrets in Secret Manager.** The DB password is injected as an environment variable that references the secret, so it never appears as plain text in the service configuration. The runtime service account may read only that one secret.
- **Least-privilege runtime identity.** A dedicated service account with only `roles/cloudsql.client` (project) and `secretAccessor` (on one secret).
- **Static files from Cloud Storage.** The load balancer sends `/static/*` straight to a backend bucket (with Cloud CDN), which takes load off Cloud Run. Nginx keeps a copy of the files as a fallback.
- **Ingress restricted to the load balancer.** The invoker binding stays public (`allUsers`) because the load balancer does not attach IAM credentials. Ingress settings are what stop direct access.
- **Modules for reusable components** (`cloud-sql`, `cloud-run`, `load-balancer`), with environment-specific values in variables.
- **Random suffix on the Cloud SQL instance name**, because Cloud SQL names cannot be reused for about a week after deletion.

## Troubleshooting

| Symptom                                                    | Cause and fix                                                                                                                                         |
| ---------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Error 403 ... API has not been used`                      | An API is not enabled yet. `terraform apply` enables them, or run `gcloud services enable <api>`. Allow a minute to propagate.                        |
| Cloud Run revision fails its startup probe                 | Read the logs: `gcloud run services logs read php-nginx-app --region europe-west1 --limit 50`. See "Problems encountered".                            |
| `curl` to the IP: handshake failed or empty reply          | The load balancer was just created and needs 5 to 10 minutes. Check that the forwarding rules exist: `gcloud compute forwarding-rules list --global`. |
| `404` on `/static/hello.txt`                               | Files were not uploaded. Run the `gcloud storage rsync` command above.                                                                                |
| `404` or `403` on the `run.app` URL                        | Expected. Ingress allows only the load balancer. Set `cloud_run_ingress = "INGRESS_TRAFFIC_ALL"` temporarily to test directly.                        |
| Terraform prompts for `var.image_tag` or `var.db_password` | The environment variables are not set in this shell.                                                                                                  |
| `Output "static_bucket_name" not found`                    | Run `terraform apply` once so outputs are written to state.                                                                                           |
| `Module not installed`                                     | Run `terraform init` after adding a module.                                                                                                           |
| PowerShell: `Invalid target ...`                           | Quote it: `terraform apply '-target=google_artifact_registry_repository.app'`.                                                                        |
| Git Bash: `Python was not found`                           | The `gcloud` wrapper cannot find Python. Use `gcloud.cmd` (the script already does).                                                                  |
| `schannel` error from curl on Windows                      | Use `curl.exe -k --ssl-no-revoke https://<ip>/`.                                                                                                      |

## Problems encountered and how they were solved

1. **Cloud Run startup probe failed although PHP-FPM was healthy.** FPM listened on `127.0.0.1:9000`, but the platform's probe connects from outside the container. Fixed by listening on all interfaces (`listen = 9000`). Port 9000 is not exposed externally, because only the ingress container's port is routed.
2. **`/healthz` returned a Google 404.** Cloud Run's front end reserves that path for external requests. The health endpoint is now `/health`.
3. **Static IP and load balancer missing after an apply.** A saved plan file was applied that had been created before the load balancer code was complete. Now every apply follows a fresh `plan -out` and a review of the summary.
4. **Renaming a resource would have destroyed the bucket.** Solved with a `moved` block, so Terraform treats it as the same resource.
5. **Cloud Run needed images before it could be created.** Solved with a two-phase first deployment (registry first, then everything else).
6. **CI sync failed:** `Output "static_bucket_name" not found`. The output was missing from the root module. Added it, and the next run passed.
7. **A Terraform plan file was committed by mistake.** It was removed from tracking and `tfplan`, `*.tfstate*` and `.terraform/` are now in `.gitignore`.
8. **Windows tooling.** The Git Bash `gcloud` wrapper could not find Python (solved with `gcloud.cmd`), and `.sh` files must keep LF line endings (`.gitattributes`).
9. **Slow local builds.** Image builds on a slow connection timed out on DNS. They succeeded on retry, and CI builds on GitHub's network anyway.

## Production readiness: what I would add

- **Environments:** `dev` and `prod` tfvars with separate state prefixes and a name prefix variable, so the script's `<prefix>-<env>-ip` naming applies
- **Private networking:** Cloud SQL with a private IP, and Direct VPC egress from Cloud Run
- **Database:** regional high availability, automated backups with point-in-time recovery, deletion protection (see `dr.md`)
- **Security:** Cloud Armor (WAF and rate limiting), a managed certificate on a real domain, Binary Authorization, container vulnerability scanning in CI, and narrower roles for the deployer service account
- **Terraform in CI:** `plan` on pull requests as a comment, a manual approval gate before `apply` on a protected environment
- **Observability:** uptime checks on `/health`, alerts on error rate and latency, log-based metrics, SLOs
- **Secrets:** generate the DB password with `random_password` and rotate it, instead of passing it in as a variable
- **Supply chain:** pin GitHub Actions to commit SHAs and enable Dependabot
- **Cost controls:** budget alerts, `min_instance_count` tuned per environment

See [`extra.md`](extra.md) for what is already included beyond the brief.
![CI/CD pipeline: test and deploy jobs passing](docs/pipeline-run.png)
