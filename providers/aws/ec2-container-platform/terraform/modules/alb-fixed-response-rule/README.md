# ALB fixed-response listener rule module

Creates an ALB listener rule that returns a fixed HTTP response, such as 503 Service Unavailable, for matching host-header or path-pattern conditions.

This is useful for maintenance routing. A consumer can place the maintenance rule ahead of a staging forwarding rule, then swap priorities during a controlled deployment.

## Outputs

- arn
- priority
