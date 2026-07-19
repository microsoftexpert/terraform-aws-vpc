###############################################################################
# Primary outputs (id + arn)
###############################################################################

output "id" {
 description = "The ID of the VPC."
 value = aws_vpc.this.id
}

output "vpc_id" {
 description = "The ID of the VPC (alias of id). Consumed by nearly every networking/compute/database sibling module."
 value = aws_vpc.this.id
}

output "arn" {
 description = <<EOT
The ARN of the VPC (cross-resource reference type:
arn:aws:ec2:<region>:<account>:vpc/<id>). Used by IAM/SCP conditions and policy
references that scope to the VPC.
EOT
 value = aws_vpc.this.arn
}

output "vpc_arn" {
 description = "The ARN of the VPC (alias of arn)."
 value = aws_vpc.this.arn
}

###############################################################################
# VPC attributes
###############################################################################

output "cidr_block" {
 description = "The primary IPv4 CIDR block of the VPC. Consumed by peering, route, and security-group rule design."
 value = aws_vpc.this.cidr_block
}

output "secondary_cidr_block_associations" {
 description = "Map of secondary IPv4 CIDR block => association id for any secondary CIDRs attached."
 value = { for c, a in aws_vpc_ipv4_cidr_block_association.secondary: c => a.id }
}

output "ipv6_cidr_block" {
 description = "The IPv6 CIDR block assigned to the VPC when assign_generated_ipv6_cidr_block is true; empty otherwise."
 value = aws_vpc.this.ipv6_cidr_block
}

output "main_route_table_id" {
 description = "The ID of the main route table created with the VPC."
 value = aws_vpc.this.main_route_table_id
}

output "default_network_acl_id" {
 description = "The ID of the default network ACL created with the VPC."
 value = aws_vpc.this.default_network_acl_id
}

output "default_security_group_id" {
 description = "The ID of the VPC's default security group, adopted and locked to deny-all by this module. Reference for audit; do not attach workloads to it."
 value = aws_default_security_group.this.id
}

###############################################################################
# Subnets
###############################################################################

output "public_subnet_ids" {
 description = "Map of public subnet name => subnet id. Consumed by load balancers and NAT placement."
 value = { for k, s in aws_subnet.public: k => s.id }
}

output "private_subnet_ids" {
 description = "Map of private subnet name => subnet id. Consumed by ECS/EKS/RDS/Lambda."
 value = { for k, s in aws_subnet.private: k => s.id }
}

output "database_subnet_ids" {
 description = "Map of database subnet name => subnet id. Consumed by tf_mod_aws_rds / aurora subnet groups."
 value = { for k, s in aws_subnet.database: k => s.id }
}

output "public_subnet_arns" {
 description = "Map of public subnet name => subnet ARN."
 value = { for k, s in aws_subnet.public: k => s.arn }
}

output "private_subnet_arns" {
 description = "Map of private subnet name => subnet ARN."
 value = { for k, s in aws_subnet.private: k => s.arn }
}

output "database_subnet_arns" {
 description = "Map of database subnet name => subnet ARN."
 value = { for k, s in aws_subnet.database: k => s.arn }
}

output "public_subnet_cidr_blocks" {
 description = "Map of public subnet name => IPv4 CIDR block."
 value = { for k, s in aws_subnet.public: k => s.cidr_block }
}

output "private_subnet_cidr_blocks" {
 description = "Map of private subnet name => IPv4 CIDR block."
 value = { for k, s in aws_subnet.private: k => s.cidr_block }
}

output "database_subnet_cidr_blocks" {
 description = "Map of database subnet name => IPv4 CIDR block."
 value = { for k, s in aws_subnet.database: k => s.cidr_block }
}

###############################################################################
# Route tables
###############################################################################

output "public_route_table_ids" {
 description = "Map of public route-table key => route-table id (one shared table under key \"shared\")."
 value = { for k, rt in aws_route_table.public: k => rt.id }
}

output "private_route_table_ids" {
 description = "Map of private route-table key => route-table id (per-AZ in per_az mode, otherwise key \"shared\"). Consumed by VPC endpoints, transit gateway, and peering routes."
 value = { for k, rt in aws_route_table.private: k => rt.id }
}

output "database_route_table_ids" {
 description = "Map of database route-table key => route-table id (key \"shared\")."
 value = { for k, rt in aws_route_table.database: k => rt.id }
}

###############################################################################
# Gateways
###############################################################################

output "internet_gateway_id" {
 description = "ID of the Internet Gateway when created (public subnets present); null otherwise."
 value = try(aws_internet_gateway.this["this"].id, null)
}

output "nat_gateway_ids" {
 description = "Map of AZ => NAT gateway id for each NAT gateway created (empty when nat_gateway_mode = none)."
 value = { for k, n in aws_nat_gateway.this: k => n.id }
}

output "nat_gateway_public_ips" {
 description = "Map of AZ => NAT gateway public (Elastic) IP. Useful for egress allow-listing on partner systems."
 value = { for k, e in aws_eip.nat: k => e.public_ip }
}

output "nat_eip_allocation_ids" {
 description = "Map of AZ => Elastic IP allocation id backing each NAT gateway."
 value = { for k, e in aws_eip.nat: k => e.id }
}

###############################################################################
# DHCP options
###############################################################################

output "dhcp_options_id" {
 description = "ID of the custom DHCP option set when one is created; null otherwise."
 value = try(aws_vpc_dhcp_options.this["this"].id, null)
}

###############################################################################
# Flow logs
###############################################################################

output "flow_log_id" {
 description = "ID of the VPC Flow Log when created (enable_flow_logs true and a destination ARN supplied); null otherwise."
 value = try(aws_flow_log.this["this"].id, null)
}

output "flow_log_arn" {
 description = "ARN of the VPC Flow Log when created; null otherwise."
 value = try(aws_flow_log.this["this"].arn, null)
}

###############################################################################
# Tags
###############################################################################

output "tags_all" {
 description = "All tags on the VPC, including those inherited from provider default_tags (resource tags win on key conflict)."
 value = aws_vpc.this.tags_all
}
