# Blue/Green Deployment Workflow

## Objective

Release a new container revision while keeping the currently active revision available for rollback. Traffic promotion is controlled through ALB listener-rule forwarding managed by CI/CD.

## Release slots

- **Blue**: one application release slot.
- **Green**: the alternate release slot.
- **Active slot**: the slot currently receiving production traffic.
- **Inactive slot**: the slot receiving the candidate release.

The slot names are logical release identities; they do not require separate Auto Scaling Groups in every deployment. The reference topology must be sized and configured for the actual application.

## Pipeline stages

1. **Validate** — run source checks, tests, configuration checks, and container build validation.
2. **Build** — build the candidate image with an immutable version identifier.
3. **Publish** — push the image to the configured container registry.
4. **Deploy candidate** — update the inactive slot on the intended EC2 fleet.
5. **Readiness check** — verify the candidate health endpoint and application behavior.
6. **Smoke test** — run application-level checks against the candidate before promotion.
7. **Promote traffic** — update relevant ALB listener rules to forward to the candidate target group.
8. **Observe** — monitor target health, application errors, latency, and relevant service indicators.
9. **Rollback if required** — restore listener rules to the previously active target group if acceptance criteria fail.

## Promotion safeguards

- Never promote a candidate before readiness and smoke tests pass.
- Make the previous revision available for the agreed rollback window.
- Promote public and internal ALB routing as one controlled release operation when both paths must move together.
- Validate listener-rule state after the change.
- Ensure the deployment identity has only the permissions required for the target environment.
- Record the image digest, release identifier, pipeline run, and promotion result.

## Rollback

Rollback should switch traffic to the previously active target group and verify target health. It should not depend on rebuilding the old image during an incident.

Database schema changes require a separate backward-compatibility plan. Traffic rollback alone cannot reverse an incompatible or destructive data migration.

## Capacity and instance considerations

Both revisions may be live on one EC2 host during staging or promotion only when sufficient host resources and non-conflicting ports are available. Define resource limits and deployment behavior explicitly. If capacity is insufficient, add temporary fleet capacity or use a separate deployment capacity strategy.

## Operational checklist

- [ ] Candidate image is immutable and traceable.
- [ ] Inactive slot is ready and has healthy targets.
- [ ] Readiness and smoke tests pass.
- [ ] Promotion plan identifies all affected listeners.
- [ ] Previous release remains available.
- [ ] Post-promotion health and error indicators are checked.
- [ ] Rollback procedure is documented and tested.
