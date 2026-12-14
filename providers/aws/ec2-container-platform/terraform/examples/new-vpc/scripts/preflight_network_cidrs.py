#!/usr/bin/env python3
"""Offline CIDR/AZ preflight for the new-VPC Terraform example."""
from __future__ import annotations

import argparse
import ipaddress
import sys


def csv_values(value: str) -> list[str]:
    return [item.strip() for item in value.split(",") if item.strip()]


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Validate new-VPC CIDR containment, overlap, and AZ/subnet counts."
    )
    parser.add_argument("--vpc-cidr", required=True)
    parser.add_argument("--availability-zones", required=True, help="Comma-separated AZ names")
    parser.add_argument("--public-subnet-cidrs", required=True, help="Comma-separated public subnet CIDRs")
    parser.add_argument("--private-subnet-cidrs", required=True, help="Comma-separated private subnet CIDRs")
    args = parser.parse_args()

    try:
        vpc = ipaddress.ip_network(args.vpc_cidr, strict=True)
        if vpc.version != 4:
            raise ValueError("vpc-cidr must be IPv4.")

        azs = csv_values(args.availability_zones)
        public = csv_values(args.public_subnet_cidrs)
        private = csv_values(args.private_subnet_cidrs)
        if not 2 <= len(azs) <= 3 or len(azs) != len(set(azs)):
            raise ValueError("Provide two or three unique Availability Zone names.")
        if len(public) != len(azs) or len(private) != len(azs):
            raise ValueError("Provide exactly one public and one private subnet CIDR per Availability Zone.")

        networks: list[tuple[str, ipaddress.IPv4Network]] = []
        for tier, values in (("public", public), ("private", private)):
            for value in values:
                network = ipaddress.ip_network(value, strict=True)
                if network.version != 4:
                    raise ValueError(f"{tier} subnet CIDR must be IPv4: {value}")
                if not network.subnet_of(vpc) or network == vpc:
                    raise ValueError(f"{tier} subnet {network} must be strictly contained in VPC {vpc}")
                networks.append((tier, network))

        for index, (tier_a, net_a) in enumerate(networks):
            for tier_b, net_b in networks[index + 1:]:
                if net_a.overlaps(net_b):
                    raise ValueError(f"Overlapping subnet CIDRs: {tier_a} {net_a} and {tier_b} {net_b}")

        print(f"PASS VPC CIDR: {vpc}")
        print(f"PASS {len(public)} public and {len(private)} private subnet CIDRs are contained and non-overlapping")
        print(f"PASS subnet placement count matches {len(azs)} unique AZs: {', '.join(azs)}")
        print("NOTE This checks CIDR math only; it does not query AWS or validate AZ availability in the selected region.")
        return 0

    except (ValueError, ipaddress.AddressValueError, ipaddress.NetmaskValueError) as exc:
        print(f"FAIL new-VPC CIDR preflight: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
