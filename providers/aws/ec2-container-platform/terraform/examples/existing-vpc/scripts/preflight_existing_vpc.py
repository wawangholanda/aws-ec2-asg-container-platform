#!/usr/bin/env python3
"""Read-only preflight for an existing-VPC Terraform deployment.

Requires AWS CLI v2 (or v1) credentials with ec2:DescribeSubnets permission.
This script never creates, modifies, or deletes AWS resources.
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys


def parse_ids(value: str, label: str) -> list[str]:
    ids = [item.strip() for item in value.split(",") if item.strip()]
    if len(ids) < 2:
        raise ValueError(f"{label}: provide at least two subnet IDs.")
    if len(ids) != len(set(ids)):
        raise ValueError(f"{label}: duplicate subnet IDs are not allowed.")
    return ids


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Check existing VPC subnet ownership and AZ spread using read-only EC2 API."
    )
    parser.add_argument("--region", required=True, help="AWS region, e.g. ap-southeast-3")
    parser.add_argument("--vpc-id", required=True, help="Existing VPC ID")
    parser.add_argument("--public-subnet-ids", required=True, help="Comma-separated public subnet IDs")
    parser.add_argument("--private-subnet-ids", required=True, help="Comma-separated private subnet IDs")
    args = parser.parse_args()

    try:
        public_ids = parse_ids(args.public_subnet_ids, "public_subnet_ids")
        private_ids = parse_ids(args.private_subnet_ids, "private_subnet_ids")
        overlap = set(public_ids) & set(private_ids)
        if overlap:
            raise ValueError(f"Subnet IDs cannot be both public and private: {', '.join(sorted(overlap))}")

        requested_ids = public_ids + private_ids
        command = [
            "aws", "ec2", "describe-subnets",
            "--region", args.region,
            "--subnet-ids", *requested_ids,
            "--output", "json",
        ]
        result = subprocess.run(command, check=True, capture_output=True, text=True)
        subnets = json.loads(result.stdout).get("Subnets", [])
        by_id = {subnet["SubnetId"]: subnet for subnet in subnets}

        missing = sorted(set(requested_ids) - set(by_id))
        if missing:
            raise ValueError(f"AWS did not return requested subnet IDs: {', '.join(missing)}")

        wrong_vpc = sorted(
            subnet_id for subnet_id, subnet in by_id.items()
            if subnet.get("VpcId") != args.vpc_id
        )
        if wrong_vpc:
            details = ", ".join(
                f"{subnet_id} (VpcId={by_id[subnet_id].get('VpcId', 'unknown')})"
                for subnet_id in wrong_vpc
            )
            raise ValueError(f"Subnets do not belong to --vpc-id {args.vpc_id}: {details}")

        for label, ids in (("public", public_ids), ("private", private_ids)):
            azs = {by_id[subnet_id].get("AvailabilityZone") for subnet_id in ids}
            azs.discard(None)
            if len(azs) < 2:
                raise ValueError(
                    f"{label} subnets must span at least two Availability Zones; found: "
                    f"{', '.join(sorted(azs)) or 'no AZ data'}"
                )
            print(f"PASS {label}: {len(ids)} subnets across {len(azs)} AZs ({', '.join(sorted(azs))})")

        print(f"PASS all {len(requested_ids)} subnets belong to VPC {args.vpc_id}")
        print("NOTE route-table intent is not verified; separately inspect IGW routes for public subnets")
        print("NOTE private-subnet egress (NAT Gateway or required VPC endpoints) is not verified")
        return 0

    except (ValueError, subprocess.CalledProcessError, FileNotFoundError, json.JSONDecodeError) as exc:
        if isinstance(exc, subprocess.CalledProcessError):
            message = exc.stderr.strip() or str(exc)
        else:
            message = str(exc)
        print(f"FAIL existing-VPC preflight: {message}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
