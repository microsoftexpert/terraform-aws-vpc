###############################################################################
# Identity
###############################################################################

variable "name" {
 description = <<EOT
Base name for the VPC and every child resource. Used as the VPC's Name tag and as
the prefix for subnet / route-table / gateway / flow-log Name tags
(e.g. "<name>-public-<key>", "<name>-igw"). Not force-new — renaming retags in
place; it does not recreate the VPC.
EOT
 type = string

 validation {
 condition = length(var.name) > 0 && length(var.name) <= 100
 error_message = "name must be 1-100 characters."
 }
}

###############################################################################
# Required arguments
###############################################################################

variable "cidr_block" {
 description = <<EOT
Primary IPv4 CIDR block for the VPC (RFC 1918, e.g. "10.0.0.0/16"). REQUIRED.
FORCE-NEW — changing the primary CIDR destroys and recreates the VPC and every
resource inside it. Plan the address layout up front. Additional ranges can be
attached non-destructively via secondary_cidr_blocks.
EOT
 type = string

 validation {
 condition = can(cidrhost(var.cidr_block, 0))
 error_message = "cidr_block must be a valid IPv4 CIDR (e.g. 10.0.0.0/16)."
 }
}

###############################################################################
# Optional VPC configuration
###############################################################################

variable "instance_tenancy" {
 description = <<EOT
Tenancy of instances launched into the VPC. "default" (the secure, low-cost
baseline) lets each instance choose its tenancy at launch. "dedicated" forces
all instances onto single-tenant hardware (a per-Region hourly fee plus a
per-instance fee) — set only when a compliance mandate requires dedicated
hardware.
EOT
 type = string
 default = "default"

 validation {
 condition = contains(["default", "dedicated"], var.instance_tenancy)
 error_message = "instance_tenancy must be one of: default, dedicated."
 }
}

variable "enable_dns_support" {
 description = "Whether DNS resolution is supported in the VPC (the Amazon-provided resolver at the.2 address). Defaults to true; almost every workload needs it."
 type = bool
 default = true
}

variable "enable_dns_hostnames" {
 description = <<EOT
Whether instances launched into the VPC receive public DNS hostnames. Defaults to
true (required for public-facing instances and many service endpoints). Set false
for fully private VPCs that resolve only private DNS.
EOT
 type = bool
 default = true
}

variable "enable_network_address_usage_metrics" {
 description = "Whether Network Address Usage (NAU) metrics are published to CloudWatch for the VPC. Defaults to false (opt-in cost)."
 type = bool
 default = false
}

variable "assign_generated_ipv6_cidr_block" {
 description = "Whether to request an Amazon-provided /56 IPv6 CIDR for the VPC. Defaults to false. When true, per-subnet ipv6_cidr_block values carve out of the assigned /56."
 type = bool
 default = false
}

variable "secondary_cidr_blocks" {
 description = <<EOT
Additional IPv4 CIDR blocks to associate with the VPC, each rendered as one
aws_vpc_ipv4_cidr_block_association. Attached non-destructively (no force-new on
the VPC). Use to extend address space without recreating the VPC.
EOT
 type = list(string)
 default = []

 validation {
 condition = alltrue([for c in var.secondary_cidr_blocks: can(cidrhost(c, 0))])
 error_message = "Every secondary_cidr_blocks entry must be a valid IPv4 CIDR."
 }
}

###############################################################################
# Subnet tiers (child collections — for_each over map(object))
#
# All three tiers share one subnet object schema. Key each map by a stable,
# caller-chosen name (e.g. "a", "b", "az1") — the key is used in Name tags and as
# the output map key, so keep it meaningful and stable.
###############################################################################

variable "public_subnets" {
 description = <<EOT
Map of public subnets keyed by a stable name. Public subnets associate with a
single shared route table that default-routes to the Internet Gateway, and they
host the NAT gateway(s). map_public_ip_on_launch defaults to true for this tier.

 public_subnets = {
 a = { availability_zone = "us-east-1a", cidr_block = "10.0.0.0/24" }
 b = { availability_zone = "us-east-1b", cidr_block = "10.0.1.0/24" }
 }

Per-subnet fields:
 - availability_zone: (Required) AZ for the subnet. FORCE-NEW.
 - cidr_block: (Required) IPv4 CIDR within a VPC range. FORCE-NEW.
 - ipv6_cidr_block: (Optional) IPv6 CIDR (requires VPC IPv6).
 - map_public_ip_on_launch: (Optional) Auto-assign public IPv4. Default true here.
 - assign_ipv6_address_on_creation: (Optional) Auto-assign IPv6 on launch.
 - enable_dns64: (Optional) NAT64 DNS for IPv6-only workloads.
 - private_dns_hostname_type_on_launch: (Optional) ip-name | resource-name.
 - tags: (Optional) Extra tags merged over module tags.
EOT
 type = map(object({
 availability_zone = string
 cidr_block = string
 ipv6_cidr_block = optional(string)
 map_public_ip_on_launch = optional(bool)
 assign_ipv6_address_on_creation = optional(bool)
 enable_dns64 = optional(bool)
 private_dns_hostname_type_on_launch = optional(string)
 tags = optional(map(string), {})
 }))
 default = {}

 validation {
 condition = alltrue([for k, s in var.public_subnets: can(cidrhost(s.cidr_block, 0))])
 error_message = "Every public_subnets value's cidr_block must be a valid IPv4 CIDR."
 }
}

variable "private_subnets" {
 description = <<EOT
Map of private (application) subnets keyed by a stable name. Private subnets get
no direct Internet route; outbound traffic egresses via NAT gateway(s) per
nat_gateway_mode. map_public_ip_on_launch defaults to false. Same per-subnet
object schema as public_subnets.

 private_subnets = {
 a = { availability_zone = "us-east-1a", cidr_block = "10.0.10.0/24" }
 b = { availability_zone = "us-east-1b", cidr_block = "10.0.11.0/24" }
 }
EOT
 type = map(object({
 availability_zone = string
 cidr_block = string
 ipv6_cidr_block = optional(string)
 map_public_ip_on_launch = optional(bool)
 assign_ipv6_address_on_creation = optional(bool)
 enable_dns64 = optional(bool)
 private_dns_hostname_type_on_launch = optional(string)
 tags = optional(map(string), {})
 }))
 default = {}

 validation {
 condition = alltrue([for k, s in var.private_subnets: can(cidrhost(s.cidr_block, 0))])
 error_message = "Every private_subnets value's cidr_block must be a valid IPv4 CIDR."
 }
}

variable "database_subnets" {
 description = <<EOT
Map of database (data-tier) subnets keyed by a stable name. Isolated by default —
they share a dedicated route table with NO default route, so they have no
outbound Internet access unless database_subnet_nat_route is enabled. Consumed by
tf_mod_aws_rds / aurora subnet groups. Same per-subnet object schema as the other
tiers; map_public_ip_on_launch defaults to false.

 database_subnets = {
 a = { availability_zone = "us-east-1a", cidr_block = "10.0.20.0/24" }
 b = { availability_zone = "us-east-1b", cidr_block = "10.0.21.0/24" }
 }
EOT
 type = map(object({
 availability_zone = string
 cidr_block = string
 ipv6_cidr_block = optional(string)
 map_public_ip_on_launch = optional(bool)
 assign_ipv6_address_on_creation = optional(bool)
 enable_dns64 = optional(bool)
 private_dns_hostname_type_on_launch = optional(string)
 tags = optional(map(string), {})
 }))
 default = {}

 validation {
 condition = alltrue([for k, s in var.database_subnets: can(cidrhost(s.cidr_block, 0))])
 error_message = "Every database_subnets value's cidr_block must be a valid IPv4 CIDR."
 }
}

###############################################################################
# NAT gateway topology
###############################################################################

variable "nat_gateway_mode" {
 description = <<EOT
NAT gateway strategy for private-subnet egress — a documented cost/HA tradeoff:

 - "single": (default) ONE NAT gateway in the first public AZ. Lowest cost;
 a single-AZ failure removes private egress. Good for non-prod.
 - "per_az": one NAT gateway per AZ that has a public subnet, with per-AZ
 private route tables. Highest availability and data-transfer
 efficiency; one EIP + NAT hourly charge per AZ. Recommended for
 production PII workloads.
 - "none": no NAT gateways; private subnets have no default route (fully
 isolated egress, e.g. when using VPC endpoints only).

NAT gateways are always placed in public subnets and require an Internet Gateway.
EOT
 type = string
 default = "single"

 validation {
 condition = contains(["single", "per_az", "none"], var.nat_gateway_mode)
 error_message = "nat_gateway_mode must be one of: single, per_az, none."
 }
}

variable "database_subnet_nat_route" {
 description = <<EOT
Whether the database route table gets a default route (0.0.0.0/0) to a NAT
gateway. Defaults to false — the secure posture keeps the data tier with no
outbound Internet access. Set true only when the data tier genuinely needs egress
(e.g. external patching) and a NAT gateway exists (nat_gateway_mode != "none").
EOT
 type = bool
 default = false
}

###############################################################################
# DHCP options (optional)
###############################################################################

variable "dhcp_options" {
 description = <<EOT
Optional custom DHCP option set, rendered as one aws_vpc_dhcp_options plus its
association. Leave null (default) to use the AWS-default DHCP options (Amazon
provided DNS, regional domain name). Set an object to override.

 - domain_name: (Optional) Suffix for resolving non-FQDNs.
 - domain_name_servers: (Optional) Up to 4 DNS server IPs ("AmazonProvidedDNS" allowed).
 - ntp_servers: (Optional) Up to 4 NTP server IPs.
 - netbios_name_servers: (Optional) Up to 4 NetBIOS server IPs.
 - netbios_node_type: (Optional) NetBIOS node type (2 recommended).
 - ipv6_address_preferred_lease_time: (Optional) Preferred IPv6 lease time.
 - tags: (Optional) Extra tags merged over module tags.
EOT
 type = object({
 domain_name = optional(string)
 domain_name_servers = optional(list(string))
 ntp_servers = optional(list(string))
 netbios_name_servers = optional(list(string))
 netbios_node_type = optional(string)
 ipv6_address_preferred_lease_time = optional(string)
 tags = optional(map(string), {})
 })
 default = null
}

###############################################################################
# VPC Flow Logs (secure-by-default — enabled when a destination is supplied)
###############################################################################

variable "enable_flow_logs" {
 description = <<EOT
Whether to enable VPC Flow Logs (secure baseline — ON by default). A flow log
is created only when this is true AND flow_log_destination_arn is set; the module
does not create the destination (a CloudWatch Log Group / S3 bucket / Firehose
stream), which is owned by a sibling module and wired in by ARN. Set false to
disable flow logging entirely (requires a documented exception).
EOT
 type = bool
 default = true
}

variable "flow_log_destination_type" {
 description = <<EOT
Destination type for VPC Flow Logs. One of:
 - "cloud-watch-logs": (default) deliver to a CloudWatch Log Group
 (requires flow_log_iam_role_arn).
 - "s3": deliver to an S3 bucket (no IAM role needed;
 supports destination_options).
 - "kinesis-data-firehose": deliver to an Amazon Data Firehose stream.
EOT
 type = string
 default = "cloud-watch-logs"

 validation {
 condition = contains(["cloud-watch-logs", "s3", "kinesis-data-firehose"], var.flow_log_destination_type)
 error_message = "flow_log_destination_type must be one of: cloud-watch-logs, s3, kinesis-data-firehose."
 }
}

variable "flow_log_destination_arn" {
 description = <<EOT
ARN of the Flow Log destination — a CloudWatch Log Group, S3 bucket, or Firehose
stream (matching flow_log_destination_type). Null (default) means no destination
is wired, so no flow log is created even when enable_flow_logs is true. Wire from
tf_mod_aws_cloudwatch_log_group (arn) or tf_mod_aws_s3_bucket (arn). Encryption of
the logs (SSE-KMS) is configured on the DESTINATION, not here.
EOT
 type = string
 default = null
}

variable "flow_log_iam_role_arn" {
 description = <<EOT
ARN of the IAM role that publishes flow logs to CloudWatch Logs, assumable by
vpc-flow-logs.amazonaws.com. REQUIRED when flow_log_destination_type is
"cloud-watch-logs"; ignored for s3 / firehose destinations (those use a resource
policy on the destination). Wire from tf_mod_aws_iam_role (arn).
EOT
 type = string
 default = null
}

variable "flow_log_traffic_type" {
 description = "Traffic to capture in flow logs: ALL (default — secure baseline), ACCEPT, or REJECT."
 type = string
 default = "ALL"

 validation {
 condition = contains(["ALL", "ACCEPT", "REJECT"], var.flow_log_traffic_type)
 error_message = "flow_log_traffic_type must be one of: ALL, ACCEPT, REJECT."
 }
}

variable "flow_log_max_aggregation_interval" {
 description = <<EOT
Maximum interval (seconds) over which packets are aggregated into a single flow
log record. Valid values: 60 (1 minute, finer-grained) or 600 (10 minutes,
default — lower cost).
EOT
 type = number
 default = 600

 validation {
 condition = contains([60, 600], var.flow_log_max_aggregation_interval)
 error_message = "flow_log_max_aggregation_interval must be 60 or 600 seconds."
 }
}

variable "flow_log_log_format" {
 description = "Custom flow log record format string. Null (default) uses the AWS default record format. See the AWS Flow Log records documentation for available fields."
 type = string
 default = null
}

variable "flow_log_destination_options" {
 description = <<EOT
S3-only delivery options for flow logs (ignored unless flow_log_destination_type
is "s3"). Null (default) uses plain-text, unpartitioned delivery.

 - file_format: (Optional) "plain-text" (default) or "parquet".
 - hive_compatible_partitions: (Optional) Hive-compatible S3 prefixes. Default false.
 - per_hour_partition: (Optional) Partition logs per hour (cheaper queries). Default false.
EOT
 type = object({
 file_format = optional(string, "plain-text")
 hive_compatible_partitions = optional(bool, false)
 per_hour_partition = optional(bool, false)
 })
 default = null
}

###############################################################################
# Universal tail
###############################################################################

variable "tags" {
 description = <<EOT
A map of tags to assign to all taggable resources created by this module (VPC,
subnets, route tables, gateways, EIPs, DHCP options, flow log). These merge with
provider-level default_tags; resource tags win on key conflict. Per-subnet and
per-DHCP tags merge over these (merge(var.tags, {Name=...}, each.value.tags)).
The computed tags_all output reflects the merged set on the VPC. Route
associations and routes are not taggable.
EOT
 type = map(string)
 default = {}
}
