# CI/CD Workflow

## Purpose

This document describes the intended application delivery workflow and the limited validation pipeline currently included in this repository.

The checked-in `.gitlab-ci.yml` performs repository-level validation only. It does not build or publish an application image, connect to AWS, change ALB listener rules, or deploy containers.

## Current repository pipeline

```mermaid
flowchart TD
  A[Git push or merge request] --> B[Terraform static validation]
  A --> C[Blue/Green routing input validation]
  B --> D[fmt check]
  D --> E[init with backend disabled]
  E --> F[terraform validate]
  C --> G[Validate active and candidate slots]
  F --> H[Pipeline result]
  G --> H
```

## Intended customer application delivery workflow

The production delivery pipeline is an implementation workstream and must be integrated with the customer's application repository, registry, AWS identity, and deployment mechanism.

```mermaid
flowchart TD
  A[Commit or release tag] --> B[Source tests and security checks]
  B --> C[Build container image]
  C --> D[Publish immutable image]
  D --> E[Deploy to inactive Blue/Green slot]
  E --> F[Candidate readiness checks]
  F --> G[Application smoke tests]
  G --> H{Both traffic paths ready?}
  H -- No --> I[Stop promotion and investigate]
  H -- Yes --> J[Promote Public and Internal production listeners]
  J --> K[Verify both listener states and application health]
  K --> L{Acceptance checks pass?}
  L -- Yes --> M[Keep new slot active; retain previous slot for rollback]
  L -- No --> N[Restore both listeners to previous slot]
  N --> O[Verify rollback]
```

## Promotion and rollback requirements

- Public and Internal production traffic must move to the same intended release slot when both serve the application.
- Candidate readiness must be checked independently on both traffic paths.
- The previous image and release configuration must remain available during the rollback window.
- Listener updates must be followed by explicit verification; do not assume two separate ALB updates are atomic.
- Database changes must follow a backward-compatible migration strategy. Listener rollback cannot reverse destructive data changes.
- CI/CD permissions must be scoped to the target environment and required AWS actions only.

## Implementation boundary

The application deployment stages above are design guidance, not a claim that a production deployment pipeline is already implemented. Customer-specific pipeline jobs, IAM permissions, secrets integration, deployment scripts, and rollback automation must be designed and tested against the target environment.
