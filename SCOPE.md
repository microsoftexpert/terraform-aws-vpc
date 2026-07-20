# terraform-aws-vpc — SCOPE

Composite **foundation** module for a secure-by-default Amazon VPC. It owns the
VPC and its full network fabric — public / private / database subnets, route
tables, an Internet Gateway, NAT gateways with Elastic IPs, DHCP options, VPC
Flow Logs (ON by default), and a locked-down default security group — so a
single module call yields a routable, observable, NPI/GLBA/FCA-aligned network.

- **Module type:** Composite (foundation — consumes no sibling module)
- **Primary resource (keystone):** `aws_vpc.this`

## In-scope resources

The module manages **all** of the following (allow-list):

- `aws_vpc` — keystone
- `aws_subnet` — public / private / database tiers (`for_each` over subnet maps)
- `aws_route_table` — per-tier / per-AZ route tables
- `aws_route` — default routes to IGW (public) and NAT (private)
- `aws_route_table_association` — subnet ↔ route table bindings
- `aws_internet_gateway` — public egress/ingress
- `aws_nat_gateway` — private-subnet outbound (one-per-AZ or single, configurable)
- `aws_eip` — Elastic IPs backing the NAT gateways
- `aws_vpc_dhcp_options` + `aws_vpc_dhcp_options_association` — DHCP option set
- `aws_flow_log` — VPC Flow Logs (enabled by default)
- `aws_default_security_group` — locked to **deny-all** ingress/egress

## Out-of-scope resources (consumed by reference)

Referenced by `arn`/`id`, never created here:

- KMS CMK for Flow Log encryption — supplied to the **destination** module (`terraform-aws-kms`), not to this module; SSE-KMS is configured on the CloudWatch Log Group / S3 bucket, so there is no `flow_log_kms_key_arn` variable here
- Flow Log destination — CloudWatch Log Group (`terraform-aws-cloudwatch-log-group`) or S3 bucket (`terraform-aws-s3-bucket`) by `arn` via `flow_log_destination_arn`
- Flow Log delivery IAM role (CloudWatch destination) — role `arn` (from `terraform-aws-iam-role`)
- Security groups, NACLs, endpoints — owned by sibling modules that consume `vpc_id`/`subnet_ids`

## Consumes

None — **foundation module.** It originates `vpc_id`, `subnet_ids`, and route
table ids that nearly every other networking/compute/database module wires in.
The only optional inputs are by-reference Flow Log targets (log group / S3
bucket ARN, delivery role ARN, KMS key ARN).

## Required IAM permissions

Least-privilege actions the Terraform identity needs:

| Action | Required for |
|---|---|
| `ec2:CreateVpc`, `ec2:DeleteVpc`, `ec2:DescribeVpcs`, `ec2:ModifyVpcAttribute` | VPC lifecycle / DNS attributes |
| `ec2:AssociateVpcCidrBlock`, `ec2:DisassociateVpcCidrBlock` | Secondary IPv4 CIDRs / Amazon IPv6 /56 (only when used) |
| `ec2:CreateSubnet`, `ec2:DeleteSubnet`, `ec2:DescribeSubnets`, `ec2:ModifySubnetAttribute` | Subnet tiers |
| `ec2:CreateRouteTable`, `ec2:DeleteRouteTable`, `ec2:CreateRoute`, `ec2:DeleteRoute`, `ec2:AssociateRouteTable`, `ec2:DisassociateRouteTable`, `ec2:DescribeRouteTables` | Routing |
| `ec2:CreateInternetGateway`, `ec2:AttachInternetGateway`, `ec2:DetachInternetGateway`, `ec2:DeleteInternetGateway` | IGW |
| `ec2:CreateNatGateway`, `ec2:DeleteNatGateway`, `ec2:DescribeNatGateways` | NAT gateways |
| `ec2:AllocateAddress`, `ec2:ReleaseAddress`, `ec2:DescribeAddresses` | NAT Elastic IPs |
| `ec2:CreateDhcpOptions`, `ec2:DeleteDhcpOptions`, `ec2:AssociateDhcpOptions` | DHCP option set |
| `ec2:CreateFlowLogs`, `ec2:DeleteFlowLogs`, `ec2:DescribeFlowLogs` | VPC Flow Logs |
| `ec2:RevokeSecurityGroupIngress`, `ec2:RevokeSecurityGroupEgress`, `ec2:DescribeSecurityGroups` | Lock the default SG |
| `ec2:CreateTags`, `ec2:DeleteTags` | Tagging all resources |
| `iam:PassRole` | Pass the Flow Log delivery role to CloudWatch Logs (CloudWatch destination only) |
| `logs:CreateLogDelivery` / `s3` write (on the target) | Flow Log delivery (destination-dependent; granted on the target, not here) |

## AWS Prerequisites

- **No service-linked role** required for core VPC resources.
- **Flow Logs (default ON):** a destination must exist — a CloudWatch Log Group
  (plus a delivery IAM role assumable by `vpc-flow-logs.amazonaws.com`) or an S3
  bucket with a delivery policy. Wire `log_destination_arn` (+ `iam_role_arn` for
  the CloudWatch path) from sibling modules.
- **CMK (optional):** SSE-KMS on the Flow Log target requires a KMS key whose
  policy grants the delivery service use of the key.
- **Quotas:** 5 VPCs per Region (soft), 200 subnets per VPC, 5 Elastic IPs per
  Region (soft — NAT gateways consume EIPs), 5 NAT gateways per AZ.
- **CIDR:** RFC 1918 block; secondary CIDRs supported. IPv6 optional.

## Emits

| Output | Description | Consumed by |
|---|---|---|
| `id` / `vpc_id` | VPC id | nearly every networking/compute/db module |
| `arn` / `vpc_arn` | VPC ARN (`arn:aws:ec2:<region>:<account>:vpc/<id>`) — cross-resource reference type | IAM/SCP/policy references |
| `cidr_block` | Primary IPv4 CIDR | peering, route, SG rule design |
| `public_subnet_ids` | Map of public subnet ids | `terraform-aws-lb`, NAT placement |
| `private_subnet_ids` | Map of private subnet ids | ECS/EKS/RDS/Lambda |
| `database_subnet_ids` | Map of database subnet ids | `terraform-aws-rds` subnet groups |
| `public_route_table_ids` / `private_route_table_ids` | Route table ids | `terraform-aws-vpc-endpoint`, `terraform-aws-transit-gateway`, peering routes |
| `default_security_group_id` | Locked default SG id | audit / reference |
| `nat_gateway_ids` / `internet_gateway_id` | Gateway ids | route targets |
| `tags_all` | All tags incl. provider `default_tags` | governance/audit |

## Provider gotchas

- **`cidr_block` and AZ placement are FORCE-NEW.** Changing a subnet's CIDR or AZ
  destroys and recreates it. Plan CIDR layout up front.
- **Destroy ordering is the #1 failure mode.** A VPC will not delete while ENIs
  remain attached (NAT gateways, endpoints, RDS/ECS/EKS ENIs, Lambda ENIs).
  Order: detach/delete consumers → NAT gateways (release EIPs) → IGW detach →
  subnets → route tables → VPC. NAT gateway deletion is slow (eventual
  consistency); EIP release lags the NAT delete.
- **NAT gateway / EIP eventual consistency.** Allow time after delete; a
  too-quick re-apply can hit "address still in use."
- **`tags` vs `tags_all`.** `var.tags` flows to every resource's `tags`;
  `tags_all` is the computed merge of resource tags over provider `default_tags`
  (resource tags win). `default_tags` is the **caller's** provider-block concern.
- **`arn` is the cross-resource reference type.** Most consumers wire `vpc_id`,
  but IAM/SCP conditions reference the VPC `arn`.
- **Default SG is adopted, not created.** `aws_default_security_group` takes over
  the VPC's existing default SG and strips its rules — it is not deleted on
  destroy, it reverts to AWS defaults.

## Secure-by-default decisions

| Posture | Default | Opt-out |
|---|---|---|
| VPC Flow Logs | **Enabled** (all traffic) | `enable_flow_logs = false` |
| Flow Log encryption | SSE on the destination; SSE-KMS when the destination uses a CMK | configured on the destination module, not here |
| Default security group | **deny-all** ingress + egress | not opt-out — secure invariant (use named SGs) |
| DNS support / hostnames | `enable_dns_support = true`, hostnames configurable | `enable_dns_hostnames = false` |
| Private subnet egress | via NAT gateway (no direct IGW route) | tier/route configuration |
| Tenancy | `default` | `instance_tenancy` override |

## Design decisions

- One composite owns the full network fabric so callers get a complete, routable
  VPC from a single call rather than wiring a dozen resources by hand.
- Three subnet tiers (public / private / database) are modeled as separate
  `map(object(...))` inputs keyed by a stable name, enabling per-AZ `for_each`
  with no `count`.
- NAT topology (single shared vs one-per-AZ) is a documented cost/HA tradeoff.
- Security groups, NACLs, endpoints, peering, and TGW attachments are
  **deliberately excluded** — they live in sibling modules that consume
  `vpc_id` / `subnet_ids`, keeping this module's blast radius to the network
  fabric itself.
