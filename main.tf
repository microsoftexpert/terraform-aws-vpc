###############################################################################
# Local topology computation
#
# Derives NAT placement and route-table layout from the subnet maps and
# nat_gateway_mode so the resource blocks below stay thin, for_each-driven, and
# free of count.
###############################################################################

locals {
 # AZs that contain a public subnet => a representative (lowest-keyed) public
 # subnet in that AZ. NAT gateways must live in a public subnet.
 public_subnet_keys_by_az = {
 for az in distinct([for k, s in var.public_subnets: s.availability_zone]):
 az => sort([for k, s in var.public_subnets: k if s.availability_zone == az])[0]
 }

 # NAT gateways to create, keyed by AZ => the public subnet key they sit in.
 nat_gateways = (var.nat_gateway_mode == "none" || length(local.public_subnet_keys_by_az) == 0
 ? {}
: var.nat_gateway_mode == "single"
 ? { (sort(keys(local.public_subnet_keys_by_az))[0]) = local.public_subnet_keys_by_az[sort(keys(local.public_subnet_keys_by_az))[0]] }
: local.public_subnet_keys_by_az # per_az)

 # Private route-table keys: one per AZ in per_az mode, otherwise one "shared".
 private_route_table_keys = (length(var.private_subnets) == 0
 ? []
: var.nat_gateway_mode == "per_az"
 ? distinct([for k, s in var.private_subnets: s.availability_zone])
: ["shared"])

 # Each private subnet => the route-table key it associates with.
 private_subnet_rt_key = {
 for k, s in var.private_subnets:
 k => var.nat_gateway_mode == "per_az" ? s.availability_zone: "shared"
 }

 # Default NAT route per private route table => NAT az key (only where one exists).
 private_nat_routes = {
 for rtk in local.private_route_table_keys:
 rtk => (var.nat_gateway_mode == "per_az"
 ? (contains(keys(local.nat_gateways), rtk) ? rtk: null)
: (length(local.nat_gateways) > 0 ? sort(keys(local.nat_gateways))[0]: null))
 }
 private_nat_routes_effective = { for k, v in local.private_nat_routes: k => v if v != null }

 # The data tier shares a single isolated route table.
 database_route_table_keys = length(var.database_subnets) > 0 ? ["shared"]: []
 database_nat_route_target = (var.database_subnet_nat_route && length(local.nat_gateways) > 0
 ? sort(keys(local.nat_gateways))[0]
: null)

 create_internet_gateway = length(var.public_subnets) > 0
 create_flow_log = var.enable_flow_logs && var.flow_log_destination_arn != null
}

###############################################################################
# VPC (keystone)
###############################################################################

resource "aws_vpc" "this" {
 cidr_block = var.cidr_block
 instance_tenancy = var.instance_tenancy

 enable_dns_support = var.enable_dns_support
 enable_dns_hostnames = var.enable_dns_hostnames
 enable_network_address_usage_metrics = var.enable_network_address_usage_metrics
 assign_generated_ipv6_cidr_block = var.assign_generated_ipv6_cidr_block

 tags = merge(var.tags, { Name = var.name })
}

###############################################################################
# Secondary IPv4 CIDR associations (optional)
###############################################################################

resource "aws_vpc_ipv4_cidr_block_association" "secondary" {
 for_each = toset(var.secondary_cidr_blocks)

 vpc_id = aws_vpc.this.id
 cidr_block = each.value
}

###############################################################################
# Default security group — adopted and locked to deny-all
#
# Declaring no ingress/egress blocks strips every rule from the VPC's default SG,
# enforcing the secure invariant that the default SG carries no traffic. Callers
# attach workloads to purpose-built security groups (tf_mod_aws_security_group).
###############################################################################

resource "aws_default_security_group" "this" {
 vpc_id = aws_vpc.this.id

 tags = merge(var.tags, { Name = "${var.name}-default-deny-all" })
}

###############################################################################
# Internet Gateway (created when public subnets exist)
###############################################################################

resource "aws_internet_gateway" "this" {
 for_each = local.create_internet_gateway ? { this = true }: {}

 vpc_id = aws_vpc.this.id

 tags = merge(var.tags, { Name = "${var.name}-igw" })
}

###############################################################################
# Subnets — public / private / database tiers
###############################################################################

resource "aws_subnet" "public" {
 for_each = var.public_subnets

 vpc_id = aws_vpc.this.id
 availability_zone = each.value.availability_zone
 cidr_block = each.value.cidr_block
 ipv6_cidr_block = try(each.value.ipv6_cidr_block, null)

 map_public_ip_on_launch = coalesce(try(each.value.map_public_ip_on_launch, null), true)
 assign_ipv6_address_on_creation = try(each.value.assign_ipv6_address_on_creation, null)
 enable_dns64 = try(each.value.enable_dns64, null)
 private_dns_hostname_type_on_launch = try(each.value.private_dns_hostname_type_on_launch, null)

 tags = merge(var.tags, { Name = "${var.name}-public-${each.key}" }, each.value.tags)
}

resource "aws_subnet" "private" {
 for_each = var.private_subnets

 vpc_id = aws_vpc.this.id
 availability_zone = each.value.availability_zone
 cidr_block = each.value.cidr_block
 ipv6_cidr_block = try(each.value.ipv6_cidr_block, null)

 map_public_ip_on_launch = coalesce(try(each.value.map_public_ip_on_launch, null), false)
 assign_ipv6_address_on_creation = try(each.value.assign_ipv6_address_on_creation, null)
 enable_dns64 = try(each.value.enable_dns64, null)
 private_dns_hostname_type_on_launch = try(each.value.private_dns_hostname_type_on_launch, null)

 tags = merge(var.tags, { Name = "${var.name}-private-${each.key}" }, each.value.tags)
}

resource "aws_subnet" "database" {
 for_each = var.database_subnets

 vpc_id = aws_vpc.this.id
 availability_zone = each.value.availability_zone
 cidr_block = each.value.cidr_block
 ipv6_cidr_block = try(each.value.ipv6_cidr_block, null)

 map_public_ip_on_launch = coalesce(try(each.value.map_public_ip_on_launch, null), false)
 assign_ipv6_address_on_creation = try(each.value.assign_ipv6_address_on_creation, null)
 enable_dns64 = try(each.value.enable_dns64, null)
 private_dns_hostname_type_on_launch = try(each.value.private_dns_hostname_type_on_launch, null)

 tags = merge(var.tags, { Name = "${var.name}-database-${each.key}" }, each.value.tags)
}

###############################################################################
# Elastic IPs + NAT gateways (keyed by AZ)
###############################################################################

resource "aws_eip" "nat" {
 for_each = local.nat_gateways

 domain = "vpc"

 tags = merge(var.tags, { Name = "${var.name}-nat-${each.key}" })
}

resource "aws_nat_gateway" "this" {
 for_each = local.nat_gateways

 allocation_id = aws_eip.nat[each.key].id
 subnet_id = aws_subnet.public[each.value].id
 connectivity_type = "public"

 tags = merge(var.tags, { Name = "${var.name}-nat-${each.key}" })

 # NAT gateways require the IGW to be attached first; explicit for clean apply.
 depends_on = [aws_internet_gateway.this]
}

###############################################################################
# Route tables
###############################################################################

# One shared public route table for all public subnets.
resource "aws_route_table" "public" {
 for_each = length(var.public_subnets) > 0 ? toset(["shared"]): toset([])

 vpc_id = aws_vpc.this.id

 tags = merge(var.tags, { Name = "${var.name}-public" })
}

# Private route tables: per-AZ in per_az mode, otherwise one shared.
resource "aws_route_table" "private" {
 for_each = toset(local.private_route_table_keys)

 vpc_id = aws_vpc.this.id

 tags = merge(var.tags, { Name = "${var.name}-private-${each.key}" })
}

# One shared, isolated route table for the data tier.
resource "aws_route_table" "database" {
 for_each = toset(local.database_route_table_keys)

 vpc_id = aws_vpc.this.id

 tags = merge(var.tags, { Name = "${var.name}-database" })
}

###############################################################################
# Default routes
###############################################################################

# Public subnets => Internet Gateway.
resource "aws_route" "public_internet" {
 for_each = local.create_internet_gateway ? toset(["shared"]): toset([])

 route_table_id = aws_route_table.public[each.key].id
 destination_cidr_block = "0.0.0.0/0"
 gateway_id = aws_internet_gateway.this["this"].id
}

# Private subnets => NAT gateway (per route-table key).
resource "aws_route" "private_nat" {
 for_each = local.private_nat_routes_effective

 route_table_id = aws_route_table.private[each.key].id
 destination_cidr_block = "0.0.0.0/0"
 nat_gateway_id = aws_nat_gateway.this[each.value].id
}

# Database subnets => NAT gateway (only when database_subnet_nat_route is true).
resource "aws_route" "database_nat" {
 for_each = local.database_nat_route_target != null ? toset(local.database_route_table_keys): toset([])

 route_table_id = aws_route_table.database[each.key].id
 destination_cidr_block = "0.0.0.0/0"
 nat_gateway_id = aws_nat_gateway.this[local.database_nat_route_target].id
}

###############################################################################
# Route table associations
###############################################################################

resource "aws_route_table_association" "public" {
 for_each = var.public_subnets

 subnet_id = aws_subnet.public[each.key].id
 route_table_id = aws_route_table.public["shared"].id
}

resource "aws_route_table_association" "private" {
 for_each = var.private_subnets

 subnet_id = aws_subnet.private[each.key].id
 route_table_id = aws_route_table.private[local.private_subnet_rt_key[each.key]].id
}

resource "aws_route_table_association" "database" {
 for_each = var.database_subnets

 subnet_id = aws_subnet.database[each.key].id
 route_table_id = aws_route_table.database["shared"].id
}

###############################################################################
# DHCP option set (optional)
###############################################################################

resource "aws_vpc_dhcp_options" "this" {
 for_each = var.dhcp_options != null ? { this = var.dhcp_options }: {}

 domain_name = try(each.value.domain_name, null)
 domain_name_servers = try(each.value.domain_name_servers, null)
 ntp_servers = try(each.value.ntp_servers, null)
 netbios_name_servers = try(each.value.netbios_name_servers, null)
 netbios_node_type = try(each.value.netbios_node_type, null)
 ipv6_address_preferred_lease_time = try(each.value.ipv6_address_preferred_lease_time, null)

 tags = merge(var.tags, { Name = "${var.name}-dhcp" }, try(each.value.tags, {}))
}

resource "aws_vpc_dhcp_options_association" "this" {
 for_each = var.dhcp_options != null ? { this = var.dhcp_options }: {}

 vpc_id = aws_vpc.this.id
 dhcp_options_id = aws_vpc_dhcp_options.this["this"].id
}

###############################################################################
# VPC Flow Logs (created when enabled AND a destination ARN is supplied)
###############################################################################

resource "aws_flow_log" "this" {
 for_each = local.create_flow_log ? { this = true }: {}

 vpc_id = aws_vpc.this.id
 traffic_type = var.flow_log_traffic_type

 log_destination_type = var.flow_log_destination_type
 log_destination = var.flow_log_destination_arn
 iam_role_arn = var.flow_log_destination_type == "cloud-watch-logs" ? var.flow_log_iam_role_arn: null
 max_aggregation_interval = var.flow_log_max_aggregation_interval
 log_format = var.flow_log_log_format

 dynamic "destination_options" {
 for_each = var.flow_log_destination_type == "s3" && var.flow_log_destination_options != null ? [var.flow_log_destination_options]: []
 content {
 file_format = try(destination_options.value.file_format, "plain-text")
 hive_compatible_partitions = try(destination_options.value.hive_compatible_partitions, false)
 per_hour_partition = try(destination_options.value.per_hour_partition, false)
 }
 }

 tags = merge(var.tags, { Name = "${var.name}-flow-log" })
}
