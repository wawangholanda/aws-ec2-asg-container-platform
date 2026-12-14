import json
import logging
import os
import time

import boto3
LOG = logging.getLogger()
LOG.setLevel(logging.INFO)


def _error_code(error):
    return getattr(error, "response", {}).get("Error", {}).get("Code", "")


def _target_descriptions(elbv2, target_group_arn, instance_id):
    try:
        response = elbv2.describe_target_health(
            TargetGroupArn=target_group_arn,
            Targets=[{"Id": instance_id}],
        )
    except Exception as error:
        if _error_code(error) in ("InvalidTarget", "TargetNotRegistered"):
            return []
        raise
    return response.get("TargetHealthDescriptions", [])


def _complete_action(autoscaling, asg_name, hook_name, token, instance_id):
    try:
        autoscaling.complete_lifecycle_action(
            AutoScalingGroupName=asg_name,
            LifecycleHookName=hook_name,
            LifecycleActionToken=token,
            LifecycleActionResult="CONTINUE",
        )
    except Exception as error:
        if _error_code(error) != "ValidationError":
            raise
        attached = autoscaling.describe_auto_scaling_instances(
            InstanceIds=[instance_id]
        ).get("AutoScalingInstances", [])
        lifecycle_action_pending = any(
            item.get("AutoScalingGroupName") == asg_name
            and item.get("LifecycleState") == "Terminating:Wait"
            for item in attached
        )
        if not lifecycle_action_pending:
            LOG.info("Lifecycle action for %s was already completed.", instance_id)
            return
        raise


def lambda_handler(event, context):
    if event.get("Event") == "autoscaling:TEST_NOTIFICATION":
        LOG.info("Received Auto Scaling lifecycle-hook test notification.")
        return {"status": "test-notification-ignored"}

    detail = event.get("detail", event)
    asg_name = detail.get("AutoScalingGroupName")
    hook_name = detail.get("LifecycleHookName")
    token = detail.get("LifecycleActionToken")
    instance_id = detail.get("EC2InstanceId")
    transition = detail.get("LifecycleTransition")

    if transition != "autoscaling:EC2_INSTANCE_TERMINATING":
        raise ValueError("Unexpected lifecycle transition: {!r}".format(transition))
    if not all([asg_name, hook_name, token, instance_id]):
        raise ValueError("Lifecycle event is missing required action fields.")

    target_group_arns = json.loads(os.environ["TARGET_GROUP_ARNS"])
    if len(target_group_arns) != 4:
        raise ValueError("Exactly four application target groups must be configured.")

    drain_timeout = int(os.environ.get("DRAIN_TIMEOUT_SECONDS", "720"))
    poll_interval = int(os.environ.get("POLL_INTERVAL_SECONDS", "10"))
    heartbeat_interval = int(os.environ.get("HEARTBEAT_INTERVAL_SECONDS", "60"))
    if drain_timeout < 1 or poll_interval < 1 or heartbeat_interval < 1:
        raise ValueError("Drain, poll, and heartbeat intervals must be positive.")

    autoscaling = boto3.client("autoscaling")
    elbv2 = boto3.client("elbv2")

    pending = set()
    for target_group_arn in target_group_arns:
        descriptions = _target_descriptions(elbv2, target_group_arn, instance_id)
        states = [
            item.get("TargetHealth", {}).get("State", "")
            for item in descriptions
        ]
        if not descriptions or all(state == "unused" for state in states):
            continue
        if not any(state == "draining" for state in states):
            try:
                elbv2.deregister_targets(
                    TargetGroupArn=target_group_arn,
                    Targets=[{"Id": instance_id}],
                )
            except Exception as error:
                if _error_code(error) not in ("InvalidTarget", "TargetNotRegistered"):
                    raise
                descriptions = _target_descriptions(
                    elbv2, target_group_arn, instance_id
                )
                states = [
                    item.get("TargetHealth", {}).get("State", "")
                    for item in descriptions
                ]
                if not descriptions or all(state == "unused" for state in states):
                    continue
        pending.add(target_group_arn)
        LOG.info("Waiting for target drain: instance=%s target_group=%s",
                 instance_id, target_group_arn)

    deadline = time.monotonic() + drain_timeout
    last_heartbeat = 0

    while pending:
        now = time.monotonic()
        if now >= deadline:
            raise TimeoutError(
                "Timed out waiting for application target draining: {}".format(
                    ", ".join(sorted(pending))
                )
            )

        if now - last_heartbeat >= heartbeat_interval:
            autoscaling.record_lifecycle_action_heartbeat(
                AutoScalingGroupName=asg_name,
                LifecycleHookName=hook_name,
                LifecycleActionToken=token,
            )
            last_heartbeat = now

        for target_group_arn in list(pending):
            descriptions = _target_descriptions(elbv2, target_group_arn, instance_id)
            states = [
                item.get("TargetHealth", {}).get("State", "")
                for item in descriptions
            ]
            if not descriptions or all(state == "unused" for state in states):
                pending.remove(target_group_arn)
                LOG.info("Target drained: instance=%s target_group=%s",
                         instance_id, target_group_arn)

        if pending:
            time.sleep(poll_interval)

    _complete_action(
        autoscaling, asg_name, hook_name, token, instance_id
    )
    LOG.info("Completed termination lifecycle action after draining instance %s.",
             instance_id)
    return {"status": "drained", "instance_id": instance_id}
