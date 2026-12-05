# Disaster Recovery Strategy

This document describes how the application would be recovered from failures of increasing size, what is already in place in this repository, and what would be changed for a production deployment.

## 1. Objectives

| Scenario | RPO (max data loss) | RTO (max downtime) |
|---|---|---|
| Bad deployment | none | 5 minutes |
| Zone outage | 0 to a few seconds | under 5 minutes (automatic failover) |
| Region outage | up to 5 minutes (replica lag) | 30 to 60 minutes (manual promotion) |
| Accidental data deletion or corruption | up to 1 minute (point-in-time recovery) | 1 to 2 hours |
| Loss of Terraform state | none | under 1 hour |

These targets are an assumption for a small web application. They would be agreed with the business, since tighter targets cost more (for example a warm standby in a second region).

## 2. Component by component

| Component | Failure domain today | Recovery approach |
|---|---|---|
| **Cloud Run** | Regional service, spread across zones by Google | Stateless, so it is redeployed from Terraform and a registry image. Previous revisions are kept and can receive traffic instantly. |
| **Container images** | Artifact Registry in `europe-west1` | Images are immutable and tagged by commit SHA, so they can be rebuilt from Git. For faster recovery, also push to a second region (see section 4). |
| **Cloud SQL (MySQL)** | One instance, one zone | HA, backups, PITR and a cross-region replica (section 3). |
| **Static files bucket** | Regional bucket | Source of truth is `app/static` in Git, and CI re-uploads on every deploy. Production would use a dual-region bucket with versioning. |
| **Load balancer and IP** | Global, managed by Google | Survives a regional outage. The reserved IP stays the same if a backend in another region is added. |
| **Secrets** | Secret Manager with automatic replication | Replicated by Google. The DB password can be regenerated and re-applied with Terraform. |
| **Terraform state** | GCS bucket with versioning | Restore a previous object version if state is damaged. Resources can also be re-imported. |
| **Code and pipeline** | GitHub | Every developer has a full clone, and the infrastructure can be applied from a laptop with the same variables. |

## 3. Database (the only stateful part)

### Current state in this repository

The test deployment uses a single-zone `db-f1-micro` instance, as the brief requires a basic setup. It does not configure backups or HA, and `deletion_protection` is a module variable that defaults to `false` here so the stack can be destroyed after the test.

### Target configuration for production

```hcl
resource "google_sql_database_instance" "main" {
  # ...
  deletion_protection = true

  settings {
    tier              = "db-n1-standard-2"
    edition           = "ENTERPRISE"
    availability_type = "REGIONAL"          # standby in another zone, automatic failover

    backup_configuration {
      enabled                        = true
      start_time                     = "02:00"
      point_in_time_recovery_enabled = true  # binary logging, restore to any second in the retention window
      transaction_log_retention_days = 7
      backup_retention_settings { retained_backups = 14 }
    }
  }
}

# Cross-region read replica, promoted if the primary region is lost
resource "google_sql_database_instance" "replica" {
  name                 = "${var.instance_name}-replica"
  master_instance_name = google_sql_database_instance.main.name
  region               = "europe-west4"
  database_version     = var.database_version
  deletion_protection  = true
  replica_configuration { failover_target = false }
  settings { tier = var.tier }
}
```

- **Zone outage:** the regional (HA) instance fails over automatically. Connections drop for about a minute, and the Cloud SQL connector reconnects.
- **Accidental deletion or bad migration:** use point-in-time recovery to **clone** the instance to a moment before the damage, verify the data, then repoint the application or copy the data back. Restoring to a new instance avoids making things worse.
- **Region outage:** promote the cross-region replica (`gcloud sql instances promote-replica`), then apply Terraform with the new region (section 5).
- **Defense against human error:** deletion protection, and a periodic logical export (`gcloud sql export sql`) to a bucket in another region, stored with a retention lock.

## 4. Region failover design

Primary region `europe-west1`, recovery region `europe-west4`.

1. Keep the **load balancer, IP and URL map** unchanged (they are global).
2. Deploy a second Cloud Run service in the recovery region. Either keep it running with `min_instance_count = 0` (cheap warm standby, cold start on failover) or create it only during an incident.
3. Add its serverless NEG as a second backend of the backend service. The load balancer sends traffic to the healthy region automatically, and prefers the closest one.
4. Push each image to a registry in both regions, using one more `docker push` in the pipeline.
5. Create the same secrets and service account in the recovery project or region, through the same modules.

In Terraform, the `cloud-run` and `load-balancer` modules take `region` as an input, so a second instance of the module is the main change.

## 5. Runbooks

**Bad deployment.**
1. Find the previous revision: `gcloud run revisions list --service php-nginx-app --region europe-west1`.
2. Send traffic back: `gcloud run services update-traffic php-nginx-app --to-revisions=<previous>=100 --region europe-west1`.
3. Revert the commit so Terraform matches. The pipeline then deploys the reverted version.

**Zone outage.** Nothing to do for Cloud Run. Confirm the SQL instance failed over (`gcloud sql instances describe`) once HA is enabled.

**Region outage.**
1. Confirm the outage on the Google Cloud status page and with the uptime check.
2. Promote the replica in the recovery region.
3. Run the pipeline or `terraform apply` with the recovery region's variables and the promoted instance's connection name.
4. Verify with `scripts/get_lb_ip.sh prod --check` and the application's `/` endpoint, which also exercises the database.
5. After recovery, create a new replica from the new primary, and decide whether to fail back.

**Data loss or corruption.**
1. Stop writes if possible (scale Cloud Run to zero or block the faulty release).
2. Note the timestamp just before the damage.
3. Clone the instance to that point in time, check the data, then redirect the application or copy the affected tables back.

**Terraform state lost or corrupted.**
1. Restore the previous object version of `terraform/state/default.tfstate` in the state bucket.
2. If it is gone, recreate the backend bucket and run `terraform import` for each resource, or rebuild in a new project.

**Credential compromise.** Rotate the database password (update the `DB_PASSWORD` GitHub secret and re-apply), and rotate the pool's trust by deleting and recreating the Workload Identity provider. There are no long-lived keys to revoke, which is why keyless authentication was used.

## 6. Monitoring and testing

- **Detection:** uptime check on `/health` through the load balancer, alerts on 5xx rate, latency, Cloud SQL replication lag and backup failures.
- **Backups are only useful if restored.** A quarterly drill restores the latest backup into a scratch instance and runs a smoke query. The result and the time it took are recorded, and compared with the RTO.
- **Game day:** twice a year, simulate a region failure on a staging environment and run the runbook above.
- **Infrastructure reproducibility** is tested continuously, because the whole stack is created from Terraform and the pipeline.

## 7. What is covered today

| Item | Status |
|---|---|
| Infrastructure fully described in code (rebuildable in a new project) | Yes |
| Images immutable and traceable to a commit | Yes |
| Rollback of a bad release by revision | Yes (Cloud Run keeps revisions) |
| Remote, versioned Terraform state | Yes |
| Secrets managed and replicated by Google | Yes |
| Cloud SQL HA, backups, PITR, replica | Designed above, not enabled in the test stack |
| Second-region Cloud Run and registry | Designed above, not deployed |
| Alerts, uptime checks, DR drills | Planned |
