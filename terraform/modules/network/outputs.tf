output "vpc_id" {
  value = aws_vpc.this.id
}

output "vpc_cidr" {
  value = aws_vpc.this.cidr_block
}

output "public_subnet_ids" {
  value = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  value = aws_subnet.private[*].id
}

output "private_route_table_id" {
  value = aws_route_table.private.id
}

output "nat_enabled" {
  value = var.enable_nat
}

output "private_subnet_cidrs" {
  description = "Chapter 8: the tools server gets a fixed address inside the first private subnet."
  value       = aws_subnet.private[*].cidr_block
}
