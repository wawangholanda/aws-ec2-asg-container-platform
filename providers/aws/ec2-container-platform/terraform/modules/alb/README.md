# Application Load Balancer module

Creates one Application Load Balancer with an HTTP listener and optional HTTPS listener.

## TLS behavior

- Without `certificate_arn`, the module creates an HTTP listener with a fixed 404 default response. This mode is for isolated examples and non-production testing only.
- With `certificate_arn`, the module creates an HTTPS listener using the supplied ACM certificate and redirects HTTP requests to HTTPS with HTTP 301.
- The certificate must be in the same AWS region as the ALB and cover the DNS name used by its listener rules.
- The root composition must open the configured HTTP and HTTPS listener ports in the ALB security group. It should use the HTTPS listener ARN for all application and health routing rules.

Listener rules are created separately with the `alb-listener-rule` and `alb-fixed-response-rule` modules.

## Inputs

- `name`, `internal`, `subnet_ids`, `security_group_ids`
- `certificate_arn` (optional for examples; required by the production composition root)
- `listener_port` (HTTP, default 80), `https_listener_port` (default 443), `ssl_policy`
- `idle_timeout`, `enable_deletion_protection`, `tags`

## Outputs

- `arn`, `dns_name`, `zone_id`
- `listener_arn` (HTTPS when configured, otherwise HTTP)
- `http_listener_arn`, `https_listener_arn`
- `security_group_ids`
