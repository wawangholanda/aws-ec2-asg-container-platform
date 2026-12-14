# Blue/Green Deployment Workflow

## Objective

Release a new container revision while keeping the currently active revision available for rollback. GitLab CI/CD controls candidate deployment, readiness validation, traffic promotion, and rollback through ALB listener rules.

## Release slots and Target Groups

- **Blue:** one application release slot.
- **Green:** the alternate application release slot.
- **Active slot:** the slot currently receiving production traffic.
- **Inactive slot:** the slot receiving the candidate release.

The architecture separates traffic paths and release slots into four application Target Groups:

| Traffic path | Blue slot | Green slot |
|---|---|---|
| Public ALB | Public Blue TG | Public Green TG |
| Internal ALB | Internal Blue TG | Internal Green TG |

A fifth, dedicated Health Target Group is attached to the ASG for ELB health evaluation. The four application Target Groups are not attached to the ASG; they are registered and deregistered separately by the relevant bootstrap and deployment operations.

## Pipeline stages

1. **Validate** — run source checks, tests, configuration checks, and container build validation.
2. **Build** — build the candidate image with an immutable version identifier.
3. **Publish** — push the image to the configured container registry.
4. **Deploy candidate** — update the inactive slot on the intended EC2 fleet.
5. **Readiness check** — verify candidate readiness through the corresponding Public and Internal application Target Groups.
6. **Smoke test** — run application-level checks against the candidate before promotion.
7. **Promote traffic** — coordinate the relevant Public and Internal ALB listener-rule updates.
8. **Verify** — confirm both traffic paths point to the intended slot and monitor target health, errors, and latency.
9. **Rollback if required** — restore listener rules to the previously active target groups if acceptance criteria fail.

## Promotion safeguards

- Never promote a candidate before readiness and smoke tests pass.
- Keep the previous revision available for the agreed rollback window.
- When both Public and Internal paths serve production, promote them as one controlled release operation.
- Verify both listener-rule states after the change; do not report success if only one path switched.
- Ensure the deployment identity has only the permissions required for the target environment.
- Record the image digest, release identifier, pipeline run, and promotion result.

## Rollback

Rollback switches both production traffic paths to the previously active slot and verifies target health. It should not depend on rebuilding the old image during an incident.

Database schema changes require a separate backward-compatibility plan. Traffic rollback alone cannot reverse an incompatible or destructive data migration.

## Capacity and instance considerations

Both revisions may be live on one EC2 host during staging or promotion only when sufficient host resources and non-conflicting ports are available. Define resource limits and deployment behavior explicitly. If capacity is insufficient, add temporary fleet capacity or use a separate deployment-capacity strategy.

## Operational checklist

- [ ] Candidate image is immutable and traceable.
- [ ] Inactive slot is deployed and has healthy targets in both required traffic paths.
- [ ] Readiness and smoke tests pass.
- [ ] Promotion plan identifies all affected production listeners.
- [ ] Public and Internal listener states are verified after promotion.
- [ ] Previous release remains available for rollback.
- [ ] Post-promotion health and error indicators are checked.
- [ ] Rollback procedure is documented and tested.
